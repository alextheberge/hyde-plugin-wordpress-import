# Hyde WordPress Import Plugin

Migrate your WordPress content to Jekyll with ease. Supports both WordPress XML exports and direct REST API imports.

## Features

- 📦 **WordPress XML Export** - Import from WordPress.com XML export files
- 🔌 **REST API Import** - Direct import from WordPress REST API
- 📝 **Posts & Pages** - Imports both posts and pages with metadata
- 🏷️ **Taxonomies** - Preserves categories and tags
- 🔄 **HTML to Markdown** - Automatic conversion of content
- ⚡ **Fast Import** - Batch processing for large sites

## Installation

### Via Hyde Marketplace
```bash
hyde plugins market install hyde.wordpress-import
```

### Manual Installation
```bash
git clone https://github.com/hyde/hyde-wordpress-import.git ~/.hyde/plugins/wordpress-import
```

## Usage

### Method 1: Import from WordPress XML Export

This is the recommended method for most users.

#### Step 1: Export from WordPress

1. Log into your WordPress admin panel
2. Go to **Tools > Export**
3. Select **All content**
4. Click **Download Export File**
5. Save the XML file (e.g., `wordpress-export.xml`)

#### Step 2: Import to Jekyll

```bash
hyde plugins run wordpress-import wordpress:import-xml '{
  "xml_file": "/path/to/wordpress-export.xml",
  "repo": "/path/to/your/jekyll/site"
}'
```

The plugin will:
- Install the `jekyll-import` gem if needed
- Parse the WordPress XML file
- Create Jekyll posts in `_posts/` directory
- Preserve front matter (title, date, categories, tags)
- Convert HTML content to Markdown

### Method 2: Import from WordPress REST API

For live WordPress sites with the REST API enabled.

#### Step 1: Configure API Connection

```bash
hyde plugins run wordpress-import wordpress:configure '{
  "api_url": "https://your-wordpress-site.com/wp-json/wp/v2"
}'
```

#### Step 2: Import Content

```bash
hyde plugins run wordpress-import wordpress:import-api '{
  "repo": "/path/to/your/jekyll/site"
}'
```

The plugin will:
- Fetch posts and pages via WordPress REST API
- Create Jekyll posts in `_posts/` directory
- Create Jekyll pages in the root directory
- Convert HTML to Markdown
- Preserve metadata

## Commands

| Command | Description |
|---------|-------------|
| `wordpress:import-xml` | Import from WordPress XML export file |
| `wordpress:import-api` | Import from WordPress REST API |
| `wordpress:configure` | Configure API URL and settings |
| `wordpress:status` | Show import history and configuration |

## Permissions

This plugin requires:

- **log**: For debugging and status messages
- **commands**: To register import commands
- **storage**: To persist configuration
- **ui**: To display progress and results
- **site_fs**: To write posts and pages to Jekyll site
- **network**: To fetch content from WordPress API
- **subprocess**: To run jekyll-import gem

## Configuration

Configuration is stored in the plugin's storage:

- `wordpress:last_import` - Timestamp of last import
- `wordpress:api_url` - WordPress REST API URL
- `wordpress:import_path` - Path to last XML import

## Examples

### Complete XML Import Workflow

```bash
# 1. Export from WordPress (via WordPress admin)
#    Tools > Export > Download Export File

# 2. Import to Jekyll
hyde plugins run wordpress-import wordpress:import-xml '{
  "xml_file": "/Users/me/Downloads/wordpress.xml",
  "repo": "/Users/me/my-blog"
}'

# 3. Review imported content
cd /Users/me/my-blog
ls _posts/

# 4. Build Jekyll site
bundle exec jekyll build
```

### API Import Workflow

```bash
# 1. Configure API
hyde plugins run wordpress-import wordpress:configure '{
  "api_url": "https://example.com/wp-json/wp/v2"
}'

# 2. Import content
hyde plugins run wordpress-import wordpress:import-api '{
  "repo": "/Users/me/my-blog"
}'

# 3. Check status
hyde plugins run wordpress-import wordpress:status '{}'

# 4. Build Jekyll site
cd /Users/me/my-blog
bundle exec jekyll build
```

### Re-import After Adding Content

```bash
# Import again to get new content
# Note: This will overwrite existing posts with same slug
hyde plugins run wordpress-import wordpress:import-xml '{
  "xml_file": "/path/to/new-export.xml",
  "repo": "/path/to/jekyll/site"
}'
```

## Post-Import Tasks

After importing, you'll need to:

### 1. Update Jekyll Configuration

Edit `_config.yml`:

```yaml
title: Your Site Title
description: Your site description
url: https://yoursite.com
baseurl: ""

# Pagination
paginate: 10
paginate_path: "/page:num/"

# Permalinks
permalink: /:year/:month/:day/:title/
```

### 2. Review Imported Posts

- Check `_posts/` directory for imported posts
- Review front matter for accuracy
- Fix any HTML-to-Markdown conversion issues

### 3. Download Images

WordPress images are referenced by URL. You can:

**Option A: Keep remote URLs** (no action needed)

**Option B: Download images locally**:

```bash
# Create images directory
mkdir -p images

# Find all image URLs in posts
grep -r "!\[.*\](http" _posts/ | cut -d'(' -f2 | cut -d')' -f1 > image-urls.txt

# Download images (using wget or curl)
while read url; do
  wget -P images/ "$url"
done < image-urls.txt

# Update image paths in posts
find _posts/ -type f -exec sed -i '' 's|https://old-site.com/wp-content/uploads|/images|g' {} +
```

### 4. Update Internal Links

```bash
# Update WordPress URLs to Jekyll URLs
find _posts/ -type f -exec sed -i '' 's|https://old-site.com/|/|g' {} +
```

### 5. Install Dependencies

```bash
cd /path/to/jekyll/site

# Install Jekyll if not already installed
gem install bundler jekyll

# Create Gemfile if needed
bundle init
bundle add jekyll

# Install dependencies
bundle install
```

## Content Conversion

### HTML to Markdown

The plugin automatically converts common HTML tags:

| HTML | Markdown |
|------|----------|
| `<h1>` - `<h6>` | `#` - `######` |
| `<strong>`, `<b>` | `**bold**` |
| `<em>`, `<i>` | `*italic*` |
| `<a href="">` | `[text](url)` |
| `<img src="">` | `![alt](url)` |
| `<code>` | `` `code` `` |
| `<pre>` | ` ```code``` ` |
| `<ul>`, `<li>` | `- item` |

**Note**: Complex HTML (tables, divs, etc.) may require manual cleanup.

### Front Matter Mapping

| WordPress | Jekyll |
|-----------|--------|
| Post Title | `title:` |
| Publish Date | `date:` |
| Categories | `categories:` |
| Tags | `tags:` |
| Post Status | (published only) |

## Troubleshooting

### Import fails with "jekyll-import not found"

**Solution**: Install the gem manually:

```bash
gem install jekyll-import
```

### Import creates empty posts

**Cause**: WordPress XML format issue

**Solution**:
1. Try exporting again from WordPress
2. Check XML file is valid (open in text editor)
3. Try API import method instead

### HTML not converting to Markdown

The plugin provides basic HTML-to-Markdown conversion. For complex HTML:

**Solution**: Use a dedicated converter:

```bash
# Install pandoc
brew install pandoc  # macOS
apt-get install pandoc  # Linux

# Convert posts
find _posts/ -name "*.md" -exec sh -c 'pandoc -f html -t markdown "$1" -o "$1.tmp" && mv "$1.tmp" "$1"' _ {} \;
```

### Images not displaying

**Cause**: Images still reference WordPress URLs

**Solutions**:
1. Leave images on WordPress (external hosting)
2. Download images and update paths (see Post-Import Tasks)
3. Use a CDN and update image URLs

### Categories/Tags not working

**Cause**: Jekyll needs category/tag pages

**Solution**: Create category/tag layouts:

```bash
# Create _layouts/category.html
# Create _layouts/tag.html
# Or use jekyll-archives plugin
```

### Import is slow

**Causes**:
- Large number of posts
- Network latency (API import)
- Large images in content

**Solutions**:
- Use XML import instead of API
- Import in batches
- Be patient (large sites can take several minutes)

## Limitations

- **Images**: Referenced by URL, not downloaded automatically
- **Custom Fields**: Not imported (WordPress-specific)
- **Shortcodes**: Not converted (WordPress-specific)
- **Widgets**: Not applicable to Jekyll
- **Comments**: Not imported (consider Disqus, utterances, etc.)
- **Plugins**: WordPress plugins don't translate to Jekyll

## Migration Checklist

- [ ] Export WordPress content
- [ ] Import to Jekyll using this plugin
- [ ] Review imported posts for accuracy
- [ ] Download images (if desired)
- [ ] Update internal links
- [ ] Configure `_config.yml`
- [ ] Choose a Jekyll theme
- [ ] Set up comments (Disqus, utterances, etc.)
- [ ] Configure SEO (jekyll-seo-tag plugin)
- [ ] Test build locally
- [ ] Deploy to hosting (GitHub Pages, Netlify, etc.)
- [ ] Redirect old URLs (if keeping same domain)

## Changelog

### v1.0.0 (2025-10-24)
- Initial release
- WordPress XML export import
- WordPress REST API import
- HTML to Markdown conversion
- Front matter generation
- Jekyll site validation

## License

MIT License - see LICENSE file

## Support

- **Issues**: [GitHub Issues](https://github.com/hyde/hyde-wordpress-import/issues)
- **Discussions**: [GitHub Discussions](https://github.com/hyde/hyde/discussions)
- **Documentation**: [Hyde Plugin Docs](https://docs.hydeui.com/plugins)

## Contributing

Contributions welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

## Related Resources

- [Jekyll Import Documentation](https://import.jekyllrb.com/docs/wordpress/)
- [WordPress Export Guide](https://wordpress.org/support/article/tools-export-screen/)
- [Moving to Jekyll from WordPress](https://jekyllrb.com/tutorials/convert-site-to-jekyll/)

## Credits

Created by the Hyde Team with ❤️ to help you escape WordPress.
