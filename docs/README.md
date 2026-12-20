# Fajita Docs

## Local preview

**Prerequisites:** Python 3 with `venv`. On macOS, install it with `brew install python3`. On Ubuntu, use `sudo apt install python3 python3-venv`.

From the `cookbooks` repository root:

```sh
./docs/bin/setup.sh    # First run or after requirements change
./docs/bin/preview.sh  # Start the live-reloading server
```

Open <http://127.0.0.1:8000/cookbooks/>. Edit Markdown in [`docs/src/`](src/) and the browser will refresh as you save. Press **Ctrl+C** in the terminal to stop the server.

### Useful options

| To… | Run from the repository root |
| --- | --- |
| Stop automatically after 10 minutes | `./docs/bin/preview.sh -t 600` |
| Use port 8001 if 8000 is busy | `./docs/env/bin/mkdocs serve --dirty -f mkdocs.yml -a 127.0.0.1:8001` |
| Rebuild every page on each save, useful when changing navigation or shared content | `./docs/env/bin/mkdocs serve -f mkdocs.yml` |

The preview script uses MkDocs’ incremental rebuilds for faster edits. MkDocs builds the preview in a fresh temporary directory each time, so you can skip `preview.sh -c` for routine previews; it runs a separate build before starting the server.

## Published site

[Fajita Docs](https://spicyfajitas.github.io/cookbooks/) is built with [Material for MkDocs](https://squidfunk.github.io/mkdocs-material/) and published to GitHub Pages by the [docs workflow](../.github/workflows/docs.yml).
