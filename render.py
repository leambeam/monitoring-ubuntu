#!/usr/bin/env python3
#
# Render the cloud-init templates in templates/ into build/, inserting
# bcrypt hashes of the passwords in certs/secrets/ into the web configs.
# Requires .env.tg and the passwords (run gen-creds.sh first).
# usage: ./render.py (requires python virtual env with requirements.txt installed)

from pathlib import Path
import bcrypt
from jinja2 import Environment, FileSystemLoader, StrictUndefined

root = Path(__file__).parent

env = Environment(
    loader=FileSystemLoader(root / "templates"),
    undefined=StrictUndefined,
    trim_blocks=True,
    lstrip_blocks=True,
    keep_trailing_newline=True,
)


def read(path):
    return (root / path).read_text(encoding="utf-8")


def web_config(path, name):
    """Return a web config with its placeholder replaced by the hash of password <name>."""
    text = read(path)
    secret = root / "certs/secrets" / name
    if not secret.is_file():
        raise SystemExit(f"render.py: no password for {name}, run ./scripts/gen-creds.sh first")
    password = secret.read_text(encoding="utf-8").strip()
    if "<bcrypt_hash>" not in text:
        raise ValueError(f"no <bcrypt_hash> placeholder in {path}")
    if not password:
        raise ValueError(f"certs/secrets/{name} is empty")
    password_hash = bcrypt.hashpw(password.encode(), bcrypt.gensalt()).decode()
    return text.replace("<bcrypt_hash>", password_hash)


env.globals["read"] = read
env.globals["web_config"] = web_config

out_dir = root / "build"
out_dir.mkdir(exist_ok=True)
out_dir.chmod(0o700, follow_symlinks=False)
template_dir = root / "templates"

for template in template_dir.glob("*.j2"):
    if template.is_file():
        # strips '.j2' from '.yaml.j2'
        target = out_dir / template.with_suffix("").name
        target.write_text(
            env.get_template(template.name).render(),
            encoding="utf-8"
            )
