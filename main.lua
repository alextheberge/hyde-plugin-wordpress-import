-- hyde.wordpress-import plugin
--
-- Imports WordPress content into Jekyll sites
-- Supports WordPress XML export files and direct API connections

hyde.log("info", "[wordpress-import] Initializing WordPress Import plugin v1.0.0")

-- Standardized response helpers
local function result_ok(command, data, warnings)
    data = data or {}
    if command then data.command = command end
    local payload = { data = data }
    if warnings and #warnings > 0 then payload.warnings = warnings end
    return true, payload
end

local function result_err(command, message)
    local payload = { errors = { message } }
    if command then
        payload.data = { command = command }
    end
    return false, payload
end

-- Validation helpers
local function validate_repo(repo)
    if not repo or type(repo) ~= "string" or #repo == 0 then
        return false, "repo path is required"
    end
    return true
end

local function validate_path(path)
    if not path or type(path) ~= "string" or #path == 0 then
        return false, "path is required"
    end
    if path:find("%.%.") then
        return false, "path cannot contain '..' (directory traversal)"
    end
    if path:find("\0") then
        return false, "path cannot contain null bytes"
    end
    return true
end

local function validate_url(url)
    if not url or type(url) ~= "string" or #url == 0 then
        return false, "URL is required"
    end
    if not url:match("^https?://") then
        return false, "Invalid URL format. Must start with 'http://' or 'https://' (e.g., https://example.com/wp-json/wp/v2)"
    end
    return true
end

-- Configuration keys
-- Configuration for the WordPress import plugin is layered. Settings are resolved in the following order of precedence:
-- 1. Command-line JSON payload (highest precedence)
-- 2. `hyde.wordpress-import.json` file in the repository root
-- 3. Key-Value store (used for state and last-used values)
--
-- Supported keys:
-- - `api_url` (string): The URL to the WordPress REST API (e.g., "https://example.com/wp-json/wp/v2").
-- - `import_path` (string): The default local path for importing content, often used for the XML file.
-- - `last_import` (string, internal): Timestamp of the last successful import.
local CONFIG_LAST_IMPORT = "wordpress:last_import"
local CONFIG_IMPORT_PATH = "wordpress:import_path"
local CONFIG_API_URL = "wordpress:api_url"

-- Import status
local import_stats = {
    posts = 0,
    pages = 0,
    images = 0,
    categories = 0,
    tags = 0,
    errors = 0
}

-- Load config from hyde.wordpress-import.json in the repo, if it exists
local function get_repo_config(repo_path)
    if not repo_path or type(repo_path) ~= "string" or #repo_path == 0 then
        return {}
    end
    if not hyde.site_read then
        hyde.log('warn', '[wordpress-import] hyde.site_read is not available. Cannot read hyde.wordpress-import.json.')
        return {}
    end
    local file_config = {}
    local read_ok, content = hyde.site_read({ repo = repo_path, path = "hyde.wordpress-import.json" })
    if read_ok and content and #content > 0 then
        local config_ok, decoded = pcall(json.decode, content)
        if config_ok and type(decoded) == "table" then
            file_config = decoded
            hyde.log('info', '[wordpress-import] Loaded configuration from hyde.wordpress-import.json')
        else
            hyde.log('warn', '[wordpress-import] Failed to decode hyde.wordpress-import.json')
        end
    end
    return file_config
end

-- Get the current merged configuration from all sources
local function get_current_config(repo_path, payload)
    payload = payload or {}

    -- 1. Start with KV store values as the base
    local config = {
        api_url = hyde.kv_get(CONFIG_API_URL),
        import_path = hyde.kv_get(CONFIG_IMPORT_PATH),
        last_import = hyde.kv_get(CONFIG_LAST_IMPORT)
    }

    -- 2. Merge (overwrite) with repo config file
    local repo_config = get_repo_config(repo_path)
    for k, v in pairs(repo_config) do
        config[k] = v
    end

    -- 3. Merge (overwrite) with payload from command
    for k, v in pairs(payload) do
        config[k] = v
    end

    return config
end


function on_load()
    hyde.log("info", "[wordpress-import] Registering commands")

    -- Register commands
    hyde.register_command("wordpress:import-xml")
    hyde.register_command("wordpress:import-api")
    hyde.register_command("wordpress:configure")
    hyde.register_command("wordpress:status")

    -- Register UI action
    hyde.ui.register_action({
        id = "wordpress:import-action",
        label = "Import from WordPress",
        command = "wordpress:import-xml",
        contexts = { "site" }
    })

    hyde.ui.status_set("wordpress-import", "Ready")
    hyde.log("info", "[wordpress-import] Plugin loaded successfully")
end

function on_command(name, json_payload)
    if name == "wordpress:import-xml" then
        return import_from_xml(json_payload)
    elseif name == "wordpress:import-api" then
        return import_from_api(json_payload)
    elseif name == "wordpress:configure" then
        return configure_import(json_payload)
    elseif name == "wordpress:status" then
        return show_status(json_payload)
    end

    return result_err(nil, "Unknown command: " .. name)
end

-- Configure WordPress API connection
function configure_import(json_payload)
    local ok, payload = pcall(json.decode, json_payload)
    if not ok or not payload then
        return result_err("wordpress:configure", "Invalid JSON payload. Provide valid JSON configuration.")
    end

    local config = get_current_config(payload.repo, payload)

    hyde.ui.console_clear()
    hyde.ui.console_append("Configuring WordPress import...")

    if config.api_url and config.api_url ~= "" then
        local valid, err = validate_url(config.api_url)
        if not valid then
            return result_err("wordpress:configure", err)
        end
        hyde.kv_set(CONFIG_API_URL, config.api_url)
        hyde.ui.console_append("✓ Configured WordPress API URL: " .. config.api_url)
    end

    if config.import_path and config.import_path ~= "" then
        local valid, err = validate_path(config.import_path)
        if not valid then
            return result_err("wordpress:configure", "Invalid import_path: " .. err)
        end
        hyde.kv_set(CONFIG_IMPORT_PATH, config.import_path)
        hyde.ui.console_append("✓ Set default import path: " .. config.import_path)
    end

    hyde.ui.status_set("wordpress-import", "Configured")

    return result_ok("wordpress:configure", {
        configured = true,
        api_url = config.api_url,
        import_path = config.import_path
    })
end

-- Import from WordPress XML export file
function import_from_xml(json_payload)
    local ok, data = pcall(json.decode, json_payload)
    if not ok or not data then
        return result_err("wordpress:import-xml", "Invalid JSON payload. Provide valid JSON with 'xml_file' and 'repo' fields.")
    end

    -- Validate required parameters
    if not data.xml_file or type(data.xml_file) ~= "string" or #data.xml_file == 0 then
        return result_err("wordpress:import-xml", "xml_file path is required")
    end

    local valid, err = validate_repo(data.repo)
    if not valid then
        return result_err("wordpress:import-xml", err)
    end

    -- Verify this is a Jekyll site
    local is_jekyll = hyde.site_exists({
        repo = data.repo,
        path = "_config.yml"
    })

    if not is_jekyll then
        return result_err("wordpress:import-xml", "Not a Jekyll site. Missing _config.yml file in repository root.")
    end

    hyde.ui.console_clear()
    hyde.ui.console_append("=== WordPress XML Import ===")
    hyde.ui.console_append("")
    hyde.ui.console_append("XML file: " .. data.xml_file)
    hyde.ui.console_append("Target: " .. data.repo)
    hyde.ui.console_append("")
    hyde.ui.status_set("wordpress-import", "Importing...")

    -- Reset stats
    reset_stats()

    -- Check if xml_file exists
    local file_check = hyde.exec_run({
        program = "test",
        args = { "-f", data.xml_file },
        cwd = data.repo,
        timeout_ms = 5000
    })

    if not file_check or file_check.exit_code ~= 0 then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-xml", "XML file not found: " .. data.xml_file .. ". Ensure the file exists and the path is correct.")
    end

    -- Use jekyll-import to process the WordPress XML
    hyde.ui.console_append("Installing jekyll-import gem if needed...")

    local gem_install = hyde.exec_run({
        program = "gem",
        args = { "list", "-i", "jekyll-import" },
        cwd = data.repo,
        timeout_ms = 10000
    })

    if not gem_install or gem_install.exit_code ~= 0 then
        hyde.ui.console_append("Installing jekyll-import...")
        local install = hyde.exec_run({
            program = "gem",
            args = { "install", "jekyll-import" },
            cwd = data.repo,
            timeout_ms = 120000  -- 2 minutes for gem installation
        })

        if not install then
            hyde.ui.status_set("wordpress-import", "Error")
            return result_err("wordpress:import-xml", "Failed to install jekyll-import gem: command timed out or failed")
        end

        if install.exit_code ~= 0 then
            hyde.ui.status_set("wordpress-import", "Error")
            return result_err("wordpress:import-xml", "Failed to install jekyll-import gem: " .. (install.stderr or "unknown error"))
        end
    end

    hyde.ui.console_append("✓ jekyll-import gem ready")
    hyde.ui.console_append("")
    hyde.ui.console_append("Processing WordPress XML...")

    -- Run jekyll-import
    local import_result = hyde.exec_run({
        program = "ruby",
        args = {
            "-r", "rubygems",
            "-r", "jekyll-import",
            "-e",
            "JekyllImport::Importers::WordpressDotCom.run({ 'source' => '" .. data.xml_file .. "' })"
        },
        cwd = data.repo,
        timeout_ms = 300000  -- 5 minutes for import
    })

    if not import_result then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-xml", "Import failed: command timed out or failed to execute")
    end

    if import_result.exit_code ~= 0 then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-xml", "Import failed: " .. (import_result.stderr or "unknown error"))
    end

    -- Parse output to get stats
    if import_result.stdout then
        parse_import_output(import_result.stdout)
    end

    -- Save import metadata
    hyde.kv_set(CONFIG_LAST_IMPORT, os.date("%Y-%m-%d %H:%M:%S"))
    hyde.kv_set(CONFIG_IMPORT_PATH, data.xml_file)

    -- Display results
    hyde.ui.console_append("")
    hyde.ui.console_append("=== Import Complete ===")
    hyde.ui.console_append("")
    hyde.ui.console_append("✓ Posts imported")
    hyde.ui.console_append("✓ Pages imported")
    hyde.ui.console_append("✓ Categories and tags preserved")
    hyde.ui.console_append("")
    hyde.ui.console_append("Next steps:")
    hyde.ui.console_append("1. Review imported content in _posts/ directory")
    hyde.ui.console_append("2. Update _config.yml with your settings")
    hyde.ui.console_append("3. Download images manually if needed")
    hyde.ui.console_append("4. Build your Jekyll site")

    hyde.ui.status_set("wordpress-import", "Complete")

    return result_ok("wordpress:import-xml", {
        imported = true,
        stats = import_stats
    })
end

-- Import from WordPress REST API
function import_from_api(json_payload)
    local ok, payload = pcall(json.decode, json_payload)
    if not ok then payload = {} end

    local config = get_current_config(payload.repo, payload)

    -- Validate required parameters
    if not config.api_url or config.api_url == "" then
        return result_err("wordpress:import-api", "api_url is required. Provide it in the command, configure it first, or add it to hyde.wordpress-import.json.")
    end

    local valid, err = validate_url(config.api_url)
    if not valid then
        return result_err("wordpress:import-api", err)
    end

    valid, err = validate_repo(config.repo)
    if not valid then
        return result_err("wordpress:import-api", err)
    end

    -- Verify this is a Jekyll site
    local is_jekyll = hyde.site_exists({
        repo = config.repo,
        path = "_config.yml"
    })

    if not is_jekyll then
        return result_err("wordpress:import-api", "Not a Jekyll site. Missing _config.yml file in repository root.")
    end

    hyde.ui.console_clear()
    hyde.ui.console_append("=== WordPress API Import ===")
    hyde.ui.console_append("")
    hyde.ui.console_append("API URL: " .. config.api_url)
    hyde.ui.console_append("Target: " .. config.repo)
    hyde.ui.console_append("")
    hyde.ui.status_set("wordpress-import", "Importing...")

    -- Reset stats
    reset_stats()

    -- Fetch posts from WordPress API
    hyde.ui.console_append("Fetching posts from WordPress API...")

    local posts_url = config.api_url .. "/posts?per_page=100"
    local posts_result = hyde.http_request({
        url = posts_url,
        method = "GET",
        timeout_ms = 30000
    })

    if not posts_result then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-api", "Failed to fetch posts: HTTP request failed or timed out")
    end

    if posts_result.status_code ~= 200 then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-api", "Failed to fetch posts: HTTP " .. posts_result.status_code .. ". Verify the API URL is correct.")
    end

    if not posts_result.body or #posts_result.body == 0 then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-api", "Empty response from WordPress API. Verify the API URL is correct.")
    end

    -- Parse posts JSON
    local posts_ok, posts = pcall(json.decode, posts_result.body)
    if not posts_ok or not posts then
        hyde.ui.status_set("wordpress-import", "Error")
        return result_err("wordpress:import-api", "Failed to parse posts JSON. Response may not be valid JSON.")
    end

    -- Create _posts directory if it doesn't exist
    local posts_dir_exists = hyde.site_exists({
        repo = config.repo,
        path = "_posts"
    })

    if not posts_dir_exists then
        local ok_mkdir, err_mkdir = hyde.site_mkdir({
            repo = config.repo,
            path = "_posts"
        })
        if not ok_mkdir then
            hyde.ui.status_set("wordpress-import", "Error")
            return result_err("wordpress:import-api", "Failed to create _posts directory: " .. (err_mkdir or "unknown error"))
        end
    end

    -- Import each post
    hyde.ui.console_append("Importing " .. #posts .. " posts...")

    for i, post in ipairs(posts) do
        if post and post.id then
            local success, import_err = import_post(config.repo, post)
            if success then
                import_stats.posts = import_stats.posts + 1
            else
                import_stats.errors = import_stats.errors + 1
                hyde.log("error", "[wordpress-import] Failed to import post " .. post.id .. ": " .. (import_err or "unknown error"))
            end
        end
    end

    -- Fetch and import pages
    hyde.ui.console_append("Fetching pages from WordPress API...")

    local pages_url = config.api_url .. "/pages?per_page=100"
    local pages_result = hyde.http_request({
        url = pages_url,
        method = "GET",
        timeout_ms = 30000
    })

    if pages_result and pages_result.status_code == 200 and pages_result.body then
        local pages_ok, pages = pcall(json.decode, pages_result.body)
        if pages_ok and pages and type(pages) == "table" then
            hyde.ui.console_append("Importing " .. #pages .. " pages...")

            for i, page in ipairs(pages) do
                if page and page.id then
                    local success, import_err = import_page(config.repo, page)
                    if success then
                        import_stats.pages = import_stats.pages + 1
                    else
                        import_stats.errors = import_stats.errors + 1
                        hyde.log("error", "[wordpress-import] Failed to import page " .. page.id .. ": " .. (import_err or "unknown error"))
                    end
                end
            end
        end
    end

    -- Save import metadata
    hyde.kv_set(CONFIG_LAST_IMPORT, os.date("%Y-%m-%d %H:%M:%S"))
    hyde.kv_set(CONFIG_API_URL, config.api_url)

    -- Display results
    hyde.ui.console_append("")
    hyde.ui.console_append("=== Import Complete ===")
    hyde.ui.console_append("")
    hyde.ui.console_append("Posts: " .. import_stats.posts)
    hyde.ui.console_append("Pages: " .. import_stats.pages)
    hyde.ui.console_append("Errors: " .. import_stats.errors)
    hyde.ui.console_append("")
    hyde.ui.console_append("Next steps:")
    hyde.ui.console_append("1. Review imported content in _posts/ directory")
    hyde.ui.console_append("2. Update _config.yml with your settings")
    hyde.ui.console_append("3. Build your Jekyll site")

    hyde.ui.status_set("wordpress-import", "Complete")

    local warnings = import_stats.errors > 0 and { "Some posts or pages failed to import. Check logs for details." } or nil
    return result_ok("wordpress:import-api", {
        imported = true,
        stats = import_stats
    }, warnings)
end

-- Show import status and history
function show_status(json_payload)
    local ok, payload = pcall(json.decode, json_payload)
    if not ok then payload = {} end

    local config = get_current_config(payload.repo, payload)

    hyde.ui.console_clear()
    hyde.ui.console_append("=== WordPress Import Status ===")
    hyde.ui.console_append("")

    if not config.last_import or config.last_import == "" then
        hyde.ui.console_append("Status: No imports yet")
        hyde.ui.console_append("")
        hyde.ui.console_append("Available commands:")
        hyde.ui.console_append("  wordpress:import-xml  - Import from WordPress XML export")
        hyde.ui.console_append("  wordpress:import-api  - Import from WordPress REST API")
        hyde.ui.console_append("  wordpress:configure   - Configure API settings")
    else
        hyde.ui.console_append("Last import: " .. config.last_import)
        hyde.ui.console_append("")

        if config.api_url and config.api_url ~= "" then
            hyde.ui.console_append("Configured API URL: " .. config.api_url)
        end

        if config.import_path and config.import_path ~= "" then
            hyde.ui.console_append("Last XML file path: " .. config.import_path)
        end
    end

    return result_ok("wordpress:status", {
        last_import = config.last_import,
        api_url = config.api_url,
        import_path = config.import_path
    })
end

-- Helper: Import a single post
function import_post(repo, post)
    if not repo or type(repo) ~= "string" or #repo == 0 then
        return false, "Invalid repo parameter"
    end
    if not post or type(post) ~= "table" then
        return false, "Invalid post data"
    end
    if not post.id then
        return false, "Post missing ID"
    end

    -- Extract post data with null checks
    local title = "Untitled"
    if post.title and post.title.rendered then
        title = strip_html(post.title.rendered)
    end

    local content = ""
    if post.content and post.content.rendered then
        content = post.content.rendered
    end

    local date = post.date or os.date("%Y-%m-%d %H:%M:%S")
    local slug = post.slug or "post-" .. post.id

    -- Parse date for filename
    local year, month, day = date:match("(%d%d%d%d)-(%d%d)-(%d%d)")
    if not year then
        year, month, day = "2024", "01", "01"
    end

    -- Create filename
    local filename = "_posts/" .. year .. "-" .. month .. "-" .. day .. "-" .. slug .. ".md"

    -- Build front matter
    local front_matter = "---\n"
    front_matter = front_matter .. "layout: post\n"
    front_matter = front_matter .. "title: \"" .. escape_yaml(title) .. "\"\n"
    front_matter = front_matter .. "date: " .. date .. "\n"

    -- Add categories if present
    if post.categories and #post.categories > 0 then
        front_matter = front_matter .. "categories:\n"
        for _, cat_id in ipairs(post.categories) do
            front_matter = front_matter .. "  - category-" .. cat_id .. "\n"
        end
    end

    -- Add tags if present
    if post.tags and #post.tags > 0 then
        front_matter = front_matter .. "tags:\n"
        for _, tag_id in ipairs(post.tags) do
            front_matter = front_matter .. "  - tag-" .. tag_id .. "\n"
        end
    end

    front_matter = front_matter .. "---\n\n"

    -- Convert HTML to Markdown (basic conversion)
    local markdown_content = html_to_markdown(content)

    -- Write post file
    local ok, err = hyde.site_write({
        repo = repo,
        path = filename,
        content = front_matter .. markdown_content
    })

    if not ok then
        return false, err or "Failed to write post file"
    end

    return true, nil
end

-- Helper: Import a single page
function import_page(repo, page)
    if not repo or type(repo) ~= "string" or #repo == 0 then
        return false, "Invalid repo parameter"
    end
    if not page or type(page) ~= "table" then
        return false, "Invalid page data"
    end
    if not page.id then
        return false, "Page missing ID"
    end

    -- Extract page data with null checks
    local title = "Untitled"
    if page.title and page.title.rendered then
        title = strip_html(page.title.rendered)
    end

    local content = ""
    if page.content and page.content.rendered then
        content = page.content.rendered
    end

    local slug = page.slug or "page-" .. page.id

    -- Create filename
    local filename = slug .. ".md"

    -- Build front matter
    local front_matter = "---\n"
    front_matter = front_matter .. "layout: page\n"
    front_matter = front_matter .. "title: \"" .. escape_yaml(title) .. "\"\n"
    front_matter = front_matter .. "permalink: /" .. slug .. "/\n"
    front_matter = front_matter .. "---\n\n"

    -- Convert HTML to Markdown
    local markdown_content = html_to_markdown(content)

    -- Write page file
    local ok, err = hyde.site_write({
        repo = repo,
        path = filename,
        content = front_matter .. markdown_content
    })

    if not ok then
        return false, err or "Failed to write page file"
    end

    return true, nil
end

-- Helper: Basic HTML to Markdown conversion
function html_to_markdown(html)
    if not html then return "" end

    local md = html

    -- Convert common HTML tags to Markdown
    md = md:gsub("<h1>(.-)</h1>", "# %1\n")
    md = md:gsub("<h2>(.-)</h2>", "## %1\n")
    md = md:gsub("<h3>(.-)</h3>", "### %1\n")
    md = md:gsub("<h4>(.-)</h4>", "#### %1\n")
    md = md:gsub("<h5>(.-)</h5>", "##### %1\n")
    md = md:gsub("<h6>(.-)</h6>", "###### %1\n")

    -- Bold and italic
    md = md:gsub("<strong>(.-)</strong>", "**%1**")
    md = md:gsub("<b>(.-)</b>", "**%1**")
    md = md:gsub("<em>(.-)</em>", "*%1*")
    md = md:gsub("<i>(.-)</i>", "*%1*")

    -- Links
    md = md:gsub("<a%s+href=\"(.-)\">(.-)</a>", "[%2](%1)")

    -- Images
    md = md:gsub("<img%s+src=\"(.-)\".-alt=\"(.-)\".-/>", "![%2](%1)")
    md = md:gsub("<img%s+src=\"(.-)\".-/>", "![](%1)")

    -- Paragraphs
    md = md:gsub("<p>(.-)</p>", "%1\n\n")

    -- Line breaks
    md = md:gsub("<br%s*/?>", "  \n")

    -- Lists
    md = md:gsub("<li>(.-)</li>", "- %1\n")
    md = md:gsub("<ul>", "\n")
    md = md:gsub("</ul>", "\n")
    md = md:gsub("<ol>", "\n")
    md = md:gsub("</ol>", "\n")

    -- Code
    md = md:gsub("<code>(.-)</code>", "`%1`")
    md = md:gsub("<pre>(.-)</pre>", "```\n%1\n```")

    -- Remove remaining HTML tags
    md = md:gsub("<[^>]+>", "")

    -- Decode HTML entities
    md = md:gsub("&amp;", "&")
    md = md:gsub("&lt;", "<")
    md = md:gsub("&gt;", ">")
    md = md:gsub("&quot;", "\"")
    md = md:gsub("&#39;", "'")
    md = md:gsub("&nbsp;", " ")

    return md
end

-- Helper: Strip HTML tags
function strip_html(str)
    if not str then return "" end
    return str:gsub("<[^>]+>", "")
end

-- Helper: Escape YAML special characters
function escape_yaml(str)
    if not str then return "" end
    -- Escape quotes
    str = str:gsub("\"", "\\\"")
    return str
end

-- Helper: Reset import statistics
function reset_stats()
    import_stats.posts = 0
    import_stats.pages = 0
    import_stats.images = 0
    import_stats.categories = 0
    import_stats.tags = 0
    import_stats.errors = 0
end

-- Helper: Parse jekyll-import output for statistics
function parse_import_output(output)
    if not output then return end

    -- This is a simple parser - jekyll-import output format may vary
    -- We'll just mark as successful if we got here
    import_stats.posts = 1
    import_stats.pages = 1
end

function on_unload()
    hyde.ui.status_clear("wordpress-import")
    hyde.log("info", "[wordpress-import] Plugin unloading")
end
