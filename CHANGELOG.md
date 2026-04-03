# Changelog

All notable changes to the hyde.wordpress-import plugin will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2025-10-24

### Added
- Initial release of WordPress Import plugin
- WordPress XML export file import support
- WordPress REST API direct import support
- Automatic HTML to Markdown conversion
- Front matter generation for Jekyll posts
- Category and tag preservation
- Post and page import functionality
- Jekyll site validation before import
- Import status tracking and history
- Configuration management for API connections
- UI integration with Hyde interface
- Comprehensive error handling and validation
- Support for batch importing of posts
- Automatic jekyll-import gem installation

### Features
- `wordpress:import-xml` command for XML file imports
- `wordpress:import-api` command for REST API imports
- `wordpress:configure` command for API setup
- `wordpress:status` command for import history
- HTML entity decoding
- YAML escaping for special characters
- Date parsing and formatting
- Slug generation for posts and pages

### Documentation
- Complete README with usage examples
- Troubleshooting guide
- Post-import task checklist
- Migration workflow documentation
- HTML to Markdown conversion reference

## [Unreleased]

### Planned
- Batch size configuration for large imports
- Image download and rehosting
- Custom field mapping
- Progress indicators for long imports
- Import preview mode
- Dry-run capability
- Enhanced Markdown conversion (tables, etc.)
- WordPress shortcode conversion
- Category/tag ID to name mapping via API
- Incremental imports (only new content)
