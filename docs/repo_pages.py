"""Add project documentation to MkDocs without copying the repository."""

import posixpath
import subprocess
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit, urlunsplit

from markdown.extensions import Extension
from markdown.treeprocessors import Treeprocessor
from mkdocs.exceptions import BuildError
from mkdocs.structure.files import File

PROJECTS = ("ansible", "kubernetes", "packer", "podman", "terraform")
EXCLUDED = {"ansible/readme.md", "kubernetes/readme.md"}
IMAGE_SUFFIXES = {".avif", ".gif", ".jpeg", ".jpg", ".png", ".svg", ".webp"}


class RepoLinkProcessor(Treeprocessor):
    def run(self, root):
        for element in root.iter():
            attribute = {"a": "href", "img": "src"}.get(element.tag)
            url = element.get(attribute) if attribute else None
            if url:
                element.set(attribute, self.rewrite(url))
        return root

    def rewrite(self, url):
        parts = urlsplit(url)
        if parts.scheme or parts.netloc or not parts.path or parts.path.startswith("/"):
            return url

        path = unquote(parts.path)
        target = posixpath.normpath(posixpath.join(posixpath.dirname(self.source), path))
        candidates = [target]
        if target in self.directories:
            candidates.extend(f"{target}/{name}" for name in ("index.md", "README.md", "readme.md"))
        for candidate in candidates:
            if candidate in self.published:
                relative = posixpath.relpath(self.published[candidate], posixpath.dirname(self.page))
                return urlunsplit(("", "", quote(relative), parts.query, parts.fragment))

        if target in self.tracked:
            kind = "blob"
        elif target in self.directories:
            kind = "tree"
        else:
            return url  # Let MkDocs report missing targets.
        rewritten = f"{self.repo_url}/{kind}/main/{quote(target)}"
        return urlunsplit(urlsplit(rewritten)._replace(query=parts.query, fragment=parts.fragment))


class RepoLinks(Extension):
    def extendMarkdown(self, md):
        # Run immediately before MkDocs resolves and validates relative links.
        md.treeprocessors.register(self.processor, "repo_links", priority=1)


repo_links = RepoLinks()


def on_config(config):
    config.markdown_extensions.append(repo_links)
    return config


def on_files(files, *, config):
    repo = Path(config.config_file_path).resolve().parent
    docs_dir = Path(config.docs_dir).resolve().relative_to(repo)
    tracked = set(
        subprocess.check_output(["git", "ls-files", "-z"], cwd=repo)
        .decode()
        .split("\0")
    ) - {""}

    # MkDocs normally copies everything under docs_dir, including ignored local files.
    published = {}
    for file in list(files):
        if file.src_dir != config.docs_dir:
            continue
        source = (docs_dir / file.src_uri).as_posix()
        if source not in tracked or (repo / source).resolve() != repo / source:
            files.remove(file)
            continue
        file.edit_uri = source
        published[source] = file.src_uri

    destinations = {file.dest_uri for file in files}
    for source in sorted(tracked):
        path = Path(source)
        if path.parts[0] not in PROJECTS or source in EXCLUDED or "_template" in path.parts:
            continue
        if path.suffix.lower() not in IMAGE_SUFFIXES | {".md"}:
            continue
        original = repo / path
        if original.resolve() != original or not original.is_file():
            continue

        if path.name.lower() == "readme.md":
            path = path.with_name("index.md")
        file = File.generated(config, path.as_posix(), abs_src_path=str(original))
        if file.src_uri in files or file.dest_uri in destinations:
            raise BuildError(f"Repository documentation conflicts with an existing page: {source}")
        file.edit_uri = source
        files.append(file)
        destinations.add(file.dest_uri)
        published[source] = file.src_uri

    processor = RepoLinkProcessor()
    processor.tracked = tracked
    processor.directories = {
        parent.as_posix() for source in tracked for parent in Path(source).parents
    }
    processor.published = published
    processor.repo_url = config.repo_url.rstrip("/")
    repo_links.processor = processor
    return files


def on_page_markdown(markdown, *, page, config, files):
    repo_links.processor.source = page.file.edit_uri or page.file.src_uri
    repo_links.processor.page = page.file.src_uri
