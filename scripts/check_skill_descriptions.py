#!/usr/bin/env python3
"""检查所有 SKILL.md 的 description 类型及字符、UTF-8 字节长度。"""

import argparse
import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    sys.exit("Missing PyYAML. Install it for this interpreter: python3 -m pip install PyYAML")


MAX_DESCRIPTION_LENGTH = 1024


def main():
    """解析 YAML 后按本库两种长度约束检查，任何异常或超限均返回非零。"""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "skills_dir", nargs="?", type=Path,
        default=Path(__file__).resolve().parents[1] / "skills",
        help="Skills source directory (default: this repository's skills/)",
    )
    root = parser.parse_args().skills_dir
    if not root.is_dir():
        parser.error(f"Skills directory does not exist: {root}")
    paths = sorted(root.rglob("SKILL.md"))
    if not paths:
        parser.error(f"No SKILL.md files found under: {root}")

    errors = []
    sizes = []
    for path in paths:
        try:
            content = path.read_text(encoding="utf-8")
            match = re.match(r"\A---\n(.*?)\n---(?:\n|\Z)", content, re.DOTALL)
            if not match:
                raise ValueError("Missing or invalid YAML frontmatter")
            metadata = yaml.safe_load(match.group(1))
            if not isinstance(metadata, dict):
                raise ValueError("Frontmatter must be a YAML mapping")
            description = metadata.get("description")
            if not isinstance(description, str) or not description.strip():
                raise ValueError("description must be a non-empty string")
            characters = len(description)
            utf8_bytes = len(description.encode("utf-8"))
            if max(characters, utf8_bytes) > MAX_DESCRIPTION_LENGTH:
                raise ValueError(
                    f"description has {characters} characters / {utf8_bytes} UTF-8 bytes; "
                    f"each limit is {MAX_DESCRIPTION_LENGTH}"
                )
            sizes.append((characters, utf8_bytes))
        except (OSError, ValueError, yaml.YAMLError) as error:
            errors.append(f"{path}: {error}")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(
        f"PASS: {len(paths)} skills; longest description: "
        f"{max(n for n, _ in sizes)} characters / "
        f"{max(n for _, n in sizes)} UTF-8 bytes (each <= {MAX_DESCRIPTION_LENGTH})"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
