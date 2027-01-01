#!/usr/bin/env python3
"""Собирает manifest.json и публикует обновление Patronus в GitHub Releases."""

import argparse
import http.client
import json
import mimetypes
import os
import re
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path
from urllib.parse import quote, urlencode, urlsplit


PLATFORMS = {"windows": "Windows", "macos": "macOS (.pkg)", "linux": "Linux (клиент)",
             "android": "Android", "server-linux": "Linux (сервер AMD64)",
             "server-linux-arm64": "Linux (сервер ARM64)"}
SERVER_ASSETS = {"server-linux": "patronus-server-linux-amd64",
                 "server-linux-arm64": "patronus-server-linux-arm64"}


def arguments():
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog="Без аргументов скрипт запросит данные в терминале. Для публикации "
               "нужны GH_TOKEN, GITHUB_TOKEN или авторизация через gh auth login "
               "с правом записи Contents в выбранный репозиторий.",
    )
    parser.add_argument("--repo", help="owner/repo или адрес репозитория на github.com")
    parser.add_argument("--version", help="версия приложения, например 1.2.0")
    notes = parser.add_mutually_exclusive_group()
    notes.add_argument("--notes", help="примечания к выпуску")
    notes.add_argument("--notes-file", type=Path, help="файл с примечаниями в UTF-8")
    for key, label in PLATFORMS.items():
        flags = ["--macos", "--mac"] if key == "macos" else ["--" + key]
        parser.add_argument(*flags, dest=key, metavar="FILE", help=f"файл для {label}")
    return parser.parse_args()


def repository_name(value):
    value = value.strip().rstrip("/")
    value = re.sub(r"^(?:https?://github\.com/|github\.com/|git@github\.com:|ssh://git@github\.com/)",
                   "", value, flags=re.IGNORECASE)
    if value.endswith(".git"):
        value = value[:-4]
    if not re.fullmatch(r"[\w-]+/[\w.-]+", value, re.ASCII) or value.split("/")[1] in {".", ".."}:
        raise ValueError("Укажите репозиторий GitHub в формате owner/repo.")
    return value


def release_files(args):
    paths = {}
    prompt = not any(getattr(args, key) for key in PLATFORMS)
    for key, label in PLATFORMS.items():
        value = input(f"Файл для {label} (Enter — пропустить): ").strip() if prompt else getattr(args, key)
        if value:
            path = Path(value).expanduser().resolve(strict=True)
            if not path.is_file():
                raise ValueError(f"Ожидался файл: {path}")
            if key in SERVER_ASSETS:
                # The installer resolves these two names by CPU architecture.
                with path.open("rb") as stream:
                    header = stream.read(20)
                machine = 183 if key == "server-linux-arm64" else 62
                if (header[:6] != b"\x7fELF\x02\x01" or
                        int.from_bytes(header[18:20], "little") != machine):
                    raise ValueError(f"Неверный формат или архитектура для {key}: {path}")
            paths[key] = path
    if not paths:
        raise ValueError("Для обновления нужен хотя бы один файл.")

    # Keep ordinary asset names. Distinct platform builds may have the same basename.
    names = {path: re.sub(r"[^A-Za-z0-9._-]+", "-", path.name).strip(".") or "update"
             for path in paths.values()}
    counts = Counter(name.casefold() for name in names.values())
    used = {"manifest.json", *SERVER_ASSETS.values()}
    assets = {}
    for key, path in paths.items():
        if key in SERVER_ASSETS:
            if path in assets:
                raise ValueError("Серверный бинарник указан как клиентский.")
            assets[path] = SERVER_ASSETS[key]
            continue
        if path in assets:
            continue
        name = names[path]
        if counts[name.casefold()] > 1 or name.casefold() in used:
            name = f"{key}-{name}"
        while name.casefold() in used:
            name = f"{key}-{name}"
        used.add(name.casefold())
        assets[path] = name
    return paths, assets


def github_token():
    for key in ("GH_TOKEN", "GITHUB_TOKEN"):
        if os.environ.get(key):
            return os.environ[key]
    if shutil.which("gh"):
        result = subprocess.run(["gh", "auth", "token", "--hostname", "github.com"],
                                capture_output=True, text=True)
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    raise ValueError("Задайте GH_TOKEN или GITHUB_TOKEN с правом Contents: write либо выполните gh auth login.")


class GitHubError(ValueError):
    def __init__(self, status, details):
        super().__init__(f"GitHub HTTP {status}: {details}")
        self.status = status


def request(token, method, url, body=None, content_type="application/json", length=None):
    target = urlsplit(url)
    if target.scheme != "https" or target.netloc not in {"api.github.com", "uploads.github.com"}:
        raise ValueError("GitHub вернул неизвестный адрес API.")
    headers = {"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json",
               "User-Agent": "patronus-release"}
    if body is not None:
        headers.update({"Content-Type": content_type,
                        "Content-Length": str(length if length is not None else len(body))})
    connection = http.client.HTTPSConnection(target.netloc, timeout=120)
    try:
        path = target.path + ("?" + target.query if target.query else "")
        connection.request(method, path, body=body, headers=headers)
        response = connection.getresponse()
        data = response.read()
        if not 200 <= response.status < 300:
            raise GitHubError(response.status, data.decode("utf-8", "replace")[:1500])
        return json.loads(data)
    finally:
        connection.close()


def encoded(value):
    return json.dumps(value, ensure_ascii=False, indent=2).encode("utf-8") + b"\n"


def protocol_version():
    root = Path(__file__).resolve().parent
    header = (root / "client/src/appversion.h").read_text(encoding="utf-8")
    cmake = (root / "client/CMakeLists.txt").read_text(encoding="utf-8")
    server = (root / "server/internal/protocol/protocol.go").read_text(encoding="utf-8")
    client_version = re.search(r'#define PATRONUS_PROTOCOL_VERSION "(\d+)"', header)
    build_version = re.search(r'PATRONUS_PROTOCOL_VERSION="(\d+)"', cmake)
    server_version = re.search(r'\bProtocolVersion\s*=\s*"(\d+)"', server)
    if not (client_version and build_version and server_version
            and client_version[1] == build_version[1] == server_version[1]):
        raise ValueError("Проверьте версии протокола клиента и сервера.")
    return client_version[1]


def publish(repo, version, notes, paths, assets):
    protocol = protocol_version()
    token = github_token()
    endpoint = f"https://api.github.com/repos/{repo}/releases"
    tag = f"v{version}"
    try:
        request(token, "GET", f"{endpoint}/tags/{quote(tag, safe='')}")
    except GitHubError as error:
        if error.status != 404:
            raise
    else:
        raise ValueError(f"Релиз {tag} уже существует.")

    # Incomplete uploads stay out of releases/latest.
    draft = request(token, "POST", endpoint, encoded(
        {"tag_name": tag, "name": tag, "body": notes, "draft": True}))
    upload = draft["upload_url"].split("{", 1)[0]
    print(f"Создан черновик: {draft['html_url']}", flush=True)
    try:
        uploaded = {}
        for path, name in assets.items():
            print(f"Загрузка {name}…", flush=True)
            with path.open("rb") as stream:
                asset = request(token, "POST", upload + "?" + urlencode({"name": name}), stream,
                                mimetypes.guess_type(name)[0] or "application/octet-stream",
                                os.fstat(stream.fileno()).st_size)
            # A draft asset can have a temporary untagged URL until publication.
            filename = asset["name"]
            url = f"https://github.com/{repo}/releases/download/{quote(tag, safe='')}/{quote(filename, safe='')}"
            uploaded[path] = {"url": url, "fileName": filename}
        manifest = {"version": version, "protocolVersion": protocol, "notes": notes,
                    "artifacts": {key: uploaded[path] for key, path in paths.items()}}
        request(token, "POST", upload + "?name=manifest.json", encoded(manifest))
        release = request(token, "PATCH", f"{endpoint}/{draft['id']}",
                          encoded({"draft": False, "make_latest": "true"}))
    except (OSError, ValueError, http.client.HTTPException, KeyboardInterrupt):
        print(f"Проверьте состояние релиза перед повтором: {draft['html_url']}", file=sys.stderr)
        raise
    print(f"Релиз опубликован: {release['html_url']}")


def main():
    args = arguments()
    repo = repository_name(args.repo or input("Репозиторий GitHub: "))
    version = (args.version or input("Версия: ")).strip().removeprefix("v")
    if not re.fullmatch(r"\d+(?:\.\d+)*(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?", version, re.ASCII):
        raise ValueError("Неверный номер версии. Пример: 1.2.0")
    paths, assets = release_files(args)
    if args.notes_file:
        notes = args.notes_file.expanduser().read_text(encoding="utf-8-sig").strip()
    else:
        notes = (args.notes or input("Примечания к выпуску: ")).strip()
    if not notes:
        raise ValueError("Примечания к выпуску пусты.")

    print(f"\nРепозиторий: https://github.com/{repo}\nВерсия: {version}\nТег: v{version}"
          "\nПубликация: последний релиз (Latest)\nМанифест: manifest.json")
    for key, label in PLATFORMS.items():
        path = paths.get(key)
        print(f"  {label}: {str(path) + ' → ' + assets[path] if path else '—'}")
    print(f"\nПримечания:\n{notes}\n")
    if input("Создать и опубликовать релиз? [да/Нет] ").strip().casefold() not in {"да", "д", "yes", "y"}:
        print("Публикация отменена.")
        return
    publish(repo, version, notes, paths, assets)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        sys.exit("\nОперация прервана.")
    except (OSError, ValueError, http.client.HTTPException) as error:
        sys.exit(f"Ошибка: {error}")
