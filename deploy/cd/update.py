#!/usr/bin/env python3
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import time
import urllib.parse
import urllib.request


STATE = Path("/opt/sausage-shop/api-cd")
APP = Path("/opt/shop-fresh-1.0/API and biznes")
REPO = "VichurinNik/BOT-MAX"
BRANCH = "ci/workshop-checks"
WORKFLOW = 477168026
SERVICE = "sausage-api"
LIVE_IMAGE = "sausage-test-sausage-api"
ROLLBACK_IMAGE = "sausage-api-cd:rollback"
COMPOSE = ["docker", "compose", "-p", "sausage-test", "-f", "compose.secure.yaml"]


BOT = "sausage-maxbot"
BOT_IMAGE = "shop-max-network:1.0"
BOT_COMPOSE = [
    *COMPOSE, "-f", "compose.private.yaml", "-f", str(APP.parent / "compose.network.yaml"),
]


def run(*args, capture=False, timeout=None, stdin=None):
    result = subprocess.run(
        list(map(str, args)), text=True, check=True,
        stdout=subprocess.PIPE if capture else None,
        timeout=timeout, stdin=stdin,
    )
    return result.stdout.strip() if capture else None


def record(name, value):
    path = STATE / name
    with tempfile.NamedTemporaryFile(mode="w", dir=STATE, delete=False) as handle:
        handle.write(value + "\n")
        temp = Path(handle.name)
    temp.replace(path)


def fetch_commit():
    repo = STATE / "source.git"
    if not (repo / "HEAD").is_file():
        run("git", "init", "--bare", "--quiet", repo)
    git = ("git", "--git-dir", repo)
    run(*git, "fetch", "--quiet", "--no-tags",
        f"https://github.com/{REPO}.git", f"refs/heads/{BRANCH}", timeout=90)
    return git, run(*git, "rev-parse", "FETCH_HEAD^{commit}", capture=True)


def ci_succeeded(sha):
    params = urllib.parse.urlencode({
        "event": "push", "branch": BRANCH, "head_sha": sha, "per_page": 10,
    })
    url = f"https://api.github.com/repos/{REPO}/actions/workflows/{WORKFLOW}/runs?{params}"
    request = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(request, timeout=20) as response:
        runs = json.load(response)["workflow_runs"]
    matching = [
        item for item in runs
        if item["head_sha"] == sha and item["head_branch"] == BRANCH
        and item["event"] == "push" and item["workflow_id"] == WORKFLOW
    ]
    if not matching:
        return False
    latest = max(matching, key=lambda item: (item["run_number"], item["run_attempt"]))
    return latest["status"] == "completed" and latest["conclusion"] == "success"


def current_api():
    container = run(*COMPOSE, "ps", "-q", SERVICE, capture=True, timeout=15)
    if len(container.splitlines()) != 1:
        raise RuntimeError("Не найден единственный работающий контейнер API.")
    image = run("docker", "inspect", "-f", "{{.Config.Image}}", container, capture=True)
    if image not in (LIVE_IMAGE, f"{LIVE_IMAGE}:latest"):
        raise RuntimeError(f"Неожиданное имя рабочего образа: {image}")
    return container, run("docker", "inspect", "-f", "{{.Image}}", container, capture=True)


def probe(container):
    subprocess.run(
        ["docker", "exec", container, "dotnet", "API and biznes.dll", "--probe"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True, timeout=12,
    )


def build_and_check(git, sha):
    image = f"sausage-api-cd:{sha}"
    with tempfile.TemporaryDirectory(prefix="candidate-", dir=STATE) as folder:
        temp = Path(folder)
        archive = temp / "source.tar"
        run(*git, "archive", "--format=tar", f"--output={archive}", sha, "API and biznes", timeout=60)
        with tarfile.open(archive) as source:
            source.extractall(temp, filter="data")
        run("docker", "build", "-t", image, temp / "API and biznes", timeout=1200)
        override = temp / "preview.yaml"
        override.write_text(
            f"services:\n  sausage-api:\n    image: {image}\n"
            "    volumes:\n      - keyring:/keys:ro\n",
            encoding="utf-8",
        )
        command = [*COMPOSE, "-f", str(override)]
        run(*command, "config", "--quiet", timeout=20)
        candidate = "bot-max-api-check-" + temp.name
        try:
            run(*command, "run", "--detach", "--no-deps", "--pull", "never",
                "--name", candidate, SERVICE, timeout=60)
            for attempt in range(15):
                try:
                    probe(candidate)
                    return image
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    if attempt < 14:
                        time.sleep(4)
            raise RuntimeError("Отдельный контейнер новой версии не прошёл проверку.")
        finally:
            subprocess.run(
                ["docker", "rm", "-f", candidate], stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL, check=False, timeout=25,
            )


def start_live(expected_image):
    run(*COMPOSE, "up", "-d", "--no-deps", "--no-build", "--pull", "never",
        "--wait", "--wait-timeout", "120", SERVICE, timeout=160)
    container, image_id = current_api()
    if image_id != expected_image:
        raise RuntimeError("Compose запустил другой образ API.")
    probe(container)


def restore(pending):
    print("Возвращаю предыдущий образ API.", flush=True)
    run("docker", "image", "tag", pending["previous_image"], LIVE_IMAGE)
    start_live(pending["previous_image"])
    record("deployed-sha", pending["previous_sha"])
    record("failed-sha", pending["candidate_sha"])
    (STATE / "pending.json").unlink()
    print("Предыдущий API восстановлен.", flush=True)


def current_bot():
    container = run(*BOT_COMPOSE, "ps", "-q", BOT, capture=True, timeout=15)
    if len(container.splitlines()) != 1:
        raise RuntimeError("Не найден единственный работающий MAX-бот.")
    if run("docker", "inspect", "-f", "{{.Config.Image}}", container, capture=True) != BOT_IMAGE:
        raise RuntimeError("MAX-бот запущен с другим образом или профилем Compose.")
    mode = run("docker", "exec", container, "printenv", "BOT_MODE", "OUTBOX_ENABLED", capture=True)
    if mode.splitlines() != ["polling", "true"]:
        raise RuntimeError("Сначала включите рабочий polling и очередь MAX.")
    return run("docker", "inspect", "-f", "{{.Image}}", container, capture=True)


def check_max(image):
    home = Path(os.environ["SHOP_HOME"])
    with (home / "max-token").open("rb") as token:
        result = run(
            "docker", "run", "--rm", "-i", "--pull", "never", "--read-only",
            "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
            "--mount", f"type=bind,src={home / 'max-ca.pem'},dst=/max-ca.pem,readonly",
            "-e", "MAX_CA_FILE=/max-ca.pem", "-e", "MAX_TLS12_ONLY=true",
            "-e", "MAX_IPV4_FAILOVER=true", "--entrypoint", "python",
            image, "-m", "sausage_bot.probe", capture=True, timeout=35, stdin=token,
        )
    if result.splitlines() != ["MAX ID: 675478520", "Webhooks: 0"]:
        raise RuntimeError("Проверка MAX не подтвердила ожидаемого бота и режим polling.")


def build_bot(git, sha):
    image = f"sausage-max-cd:{sha}"
    with tempfile.TemporaryDirectory(prefix="max-candidate-", dir=STATE) as folder:
        temp = Path(folder)
        archive = temp / "source.tar"
        run(*git, "archive", "--format=tar", f"--output={archive}", sha, "SausageShop.MaxBot", timeout=60)
        with tarfile.open(archive) as source:
            source.extractall(temp, filter="data")
        run("docker", "build", "-t", image, temp / "SausageShop.MaxBot", timeout=1200)
    check_max(image)
    return run("docker", "image", "inspect", "-f", "{{.Id}}", image, capture=True)


def start_bot(image):
    run("docker", "image", "tag", image, BOT_IMAGE)
    run(
        *BOT_COMPOSE, "up", "-d", "--no-deps", "--no-build", "--pull", "never",
        "--wait", "--wait-timeout", "150", BOT, timeout=200,
    )
    if current_bot() != image:
        raise RuntimeError("Compose запустил другой образ MAX.")


def restore_bot(pending_path):
    pending = json.loads(pending_path.read_text(encoding="utf-8"))
    start_bot(pending["previous_image"])
    record("max-deployed", pending["previous"])
    record("max-failed-sha", pending["candidate_sha"])
    pending_path.unlink()
    print("Предыдущий MAX-бот восстановлен.", flush=True)


def update_bot(git, sha):
    if (STATE / "max-failed-sha").exists() and (STATE / "max-failed-sha").read_text().strip() == sha:
        print(f"MAX {sha} уже не прошёл запуск. Работает предыдущая версия.")
        return
    old_image = current_bot()
    deployed_path = STATE / "max-deployed"
    previous = deployed_path.read_text().strip() if deployed_path.exists() else ""
    if previous == f"{sha} {old_image}":
        return
    run(*BOT_COMPOSE, "config", "--quiet", timeout=20)
    image = build_bot(git, sha)
    if fetch_commit()[1] != sha or not ci_succeeded(sha):
        print("Пока собирался MAX, ветка или проверки изменились.")
        return
    if image == old_image:
        record("max-deployed", f"{sha} {image}")
        return
    run("docker", "image", "tag", old_image, "sausage-max-cd:rollback")
    pending_path = STATE / "max-pending.json"
    record(pending_path.name, json.dumps({
        "previous": previous, "previous_image": old_image, "candidate_sha": sha,
    }))
    try:
        start_bot(image)
        check_max(image)
        record("max-deployed", f"{sha} {image}")
    except Exception:
        restore_bot(pending_path)
        raise
    pending_path.unlink()
    print(f"Обновление MAX завершено: {sha}", flush=True)


def update():
    pending_path = STATE / "pending.json"
    if pending_path.is_file():
        restore(json.loads(pending_path.read_text(encoding="utf-8")))
        return

    bot_pending = STATE / "max-pending.json"
    if bot_pending.is_file():
        restore_bot(bot_pending)
        return

    deployed = (STATE / "deployed-sha").read_text(encoding="utf-8").strip()
    git, sha = fetch_commit()
    if not ci_succeeded(sha):
        print(f"GitHub ещё не подтвердил успех проверок для {sha}.")
        return
    if sha == deployed:
        container, running_image = current_api()
        deployed_image = run(
            "docker", "image", "inspect", "-f", "{{.Id}}",
            f"sausage-api-cd:{sha}", capture=True,
        )
        if running_image != deployed_image:
            raise RuntimeError("Запущенный образ не совпадает с отмеченной версией API.")
        probe(container)
        print(f"API уже актуален и отвечает: {sha}")
        update_bot(git, sha)
        return
    failed = STATE / "failed-sha"
    if failed.is_file() and failed.read_text(encoding="utf-8").strip() == sha:
        print(f"Версия {sha} уже не прошла проверку запуска. Работает предыдущая.")
        return

    preview_image = build_and_check(git, sha)
    # Do not publish a candidate superseded while the image was building.
    if fetch_commit()[1] != sha or not ci_succeeded(sha):
        print("Пока шла сборка, ветка или статус проверок изменились. Жду следующего запуска.")
        return
    container, old_id = current_api()
    probe(container)
    new_id = run("docker", "image", "inspect", "-f", "{{.Id}}", preview_image, capture=True)
    pending = {"previous_image": old_id, "previous_sha": deployed, "candidate_sha": sha}
    run("docker", "image", "tag", old_id, ROLLBACK_IMAGE)
    record("pending.json", json.dumps(pending))
    try:
        run("docker", "image", "tag", new_id, LIVE_IMAGE)
        start_live(new_id)
        record("deployed-sha", sha)
    except Exception:
        restore(pending)
        raise
    pending_path.unlink()
    print(f"Обновление API завершено: {sha}", flush=True)
    update_bot(git, sha)


def main():
    os.chdir(APP)
    os.environ.update({
        "SHOP_HOME": "/opt/sausage-secrets",
        "BUSINESS_ZONE": "Europe/Samara",
        "COMPOSE_DISABLE_ENV_FILE": "1",
        "GIT_TERMINAL_PROMPT": "0",
    })
    with (STATE / "deploy.lock").open("a", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("API уже обновляется.")
            return
        update()


if __name__ == "__main__":
    main()
