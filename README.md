# Omni Documentation

Documentation for [Omni](https://github.com/getomnico/omni) — an open-source AI assistant and search platform for your organization's data.

## What is Omni?

Omni is a self-hostable alternative to Glean. It provides:

- **Unified Search** — Search across Google Workspace, Atlassian, websites, and more from a single interface
- **AI Assistant** — Ask questions and get answers with citations from your connected data sources
- **Permission Inheritance** — Users only see content they have access to in the underlying sources

## Documentation Structure

```
├── index.mdx                 # Home page
├── quickstart.mdx            # Getting started guide
├── architecture.mdx          # System architecture overview
├── deployment/               # Deployment guides
│   ├── overview.mdx
│   ├── docker-compose.mdx
│   ├── aws-terraform.mdx
│   └── ...
├── connectors/               # Data source connectors
│   ├── overview.mdx
│   ├── google-workspace.mdx
│   ├── atlassian.mdx
│   └── web.mdx
└── docs.json                 # Mintlify configuration
```

## Local Development

Install the [Mintlify CLI](https://www.npmjs.com/package/mintlify):

```bash
npm i -g mintlify
```

Run the development server:

```bash
mintlify dev
```

Preview at `http://localhost:3000`

## Contributing

1. Create a branch for your changes
2. Run `mint dev` to preview locally
3. Submit a pull request

## Resources

- [Omni GitHub Repository](https://github.com/getomnico/omni)
- [Mintlify Documentation](https://mintlify.com/docs)
