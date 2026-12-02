# Intro

If you're looking for my personal website / blog, feel free to [check it out](https://shell.lug.mtu.edu/~adam/)

## Overview

This is the website for my documentation! The aim is to keep it up to date with my homelab and to allow others to learn from the publicly hosted docs when they ask about my homelab.

For full documentation regarding the infrastructure of this site, visit the [MkDocs website](https://www.mkdocs.org) or the [Material for MkDocs website](https://squidfunk.github.io/mkdocs-material/).

## Usage

### Editing Repo

Feel free to fork and modify for your own usage.

Markdown documentation files are stored in the `./docs/` folder. Run the `./bin/setup.sh` script to set up a python virtual environment to be able to run `./bin/preview.sh` and view changes locally before pushing to your repo. I edit my docs in WSL instances - you can edit anywhere but the scripts are only supported on Linux.

### CI

CI rebuilds and publishes the site only when a push to `main` changes the docs - see `.github/workflows/ci.yml`:

```yml
    paths:
      - "docs/**"
      - "mkdocs.yml"
      - ".github/workflows/ci.yml"
```

Pushes that don't touch these paths don't start a workflow run at all, so there are no skipped runs. To rebuild by hand, run the workflow from the Actions tab (`workflow_dispatch`).

## Links

[GitHub Actions](https://github.com/features/actions)

[GitHub Pages](https://pages.github.com/)
