# AI toolbox

Keep your AI clients on the host. Give them one Linux container for installing
tools, processing files and running experiments. Any client with shell access
can use `docker exec ai-toolbox …` from any project. No MCP server is needed.

**This keeps installations off your host. It does not sandbox the AI client.**
An agent with unrestricted host shell or Docker access can bypass these
instructions. Unrestricted control of a [rootful Docker daemon](https://docs.docker.com/engine/security/#docker-daemon-attack-surface)
is effectively host administrator access. Don't grant it just to use this repo.
Use this toolbox only with mutually trusted clients.

## Two ways to use it

- **Ad hoc work:** open this checkout in your agent. [AGENTS.md](AGENTS.md)
  tells it to put local results under `scratch/<task>/`, outside version
  control. That directory is not mounted or sent to the image build.
- **Other projects:** copy the [global instructions](#example-agentsmd) below
  into your client's global instruction file. No need to change directories.

## Start it

Use Docker Engine with Linux containers, BuildKit and Docker Compose v2 or
newer. Select your approved local Docker context in each client (replace
`default` below if needed). Verify that the endpoint is local and Docker's
proxy settings contain no credentials: Docker may inject them into containers.
Run these commands yourself from the cloned repository:

```sh
export DOCKER_CONTEXT=default
docker compose config -q &&
docker compose up -d --build --no-recreate &&
docker compose exec -T toolbox sh -ec '
  id
  test "$(id -u)" != 0
  test -w /workspace
  test ! -S /var/run/docker.sock
  node --version
  npm --version
  python3 --version
'
```

Expect the `node` user, not root. The container stays running between tasks
and restarts with Docker unless explicitly stopped. Its fixed name means you
can run one instance per Docker daemon. Resume it with `docker compose start`.
`--no-recreate` protects an existing toolbox but leaves image changes unapplied.

The [Node 24 Debian slim image](https://github.com/nodejs/docker-node) provides
Node.js and npm. The Dockerfile adds Python with venv and development headers,
a C/C++ toolchain, Git, curl, ripgrep, jq, SQLite, Poppler PDF tools and archive
utilities. The compiler and headers cost space but let jobs build native Python
and npm extensions without first installing a compiler as root. Install larger
tools such as office suites or browsers only when needed.

## Try a task

No project directory is mounted. A fresh directory avoids name collisions, not
access by other agents: all jobs share the same user, filesystem and tools.
Use separate environments for unrelated trust levels.

Run this in a POSIX host shell. It creates a unique scratch directory, sends a
small CSV to the container, creates a Python environment and prints the total.

```sh
job=$(docker exec ai-toolbox mktemp -d /workspace/job.XXXXXXXX) &&
printf 'amount\n12\n30\n' | docker exec -i -w "$job" ai-toolbox sh -c 'cat > input.csv' &&
docker exec -w "$job" ai-toolbox python3 -m venv .venv &&
docker exec -w "$job" ai-toolbox .venv/bin/python -c \
  'import csv; print(sum(int(r["amount"]) for r in csv.DictReader(open("input.csv"))))'
```

Expected output: `42`. Use `-i` without `-t` for binary data. For example, with
the same `$job` and a PDF you have approved for processing:

```sh
(set -C; docker exec -i -w "$job" ai-toolbox pdftotext - - < input.pdf > output.txt)
```

The host shell creates `output.txt` as your user. `set -C` prevents overwriting
an existing regular file. Check the exit status before using the output.

## Install tools

Use the job's [Python virtual environment](https://docs.python.org/3.13/library/venv.html)
instead of changing Debian's system Python. The commands below assume `$job`
and its `.venv` from the smoke test above.

```sh
docker exec -w "$job" ai-toolbox .venv/bin/python -m pip install requests
docker exec -w "$job" ai-toolbox npm install --prefix . papaparse
```

For reusable Node CLIs, `npm install -g` runs as `node` with a user-owned
prefix. For Debian packages, run only the installation as container root.
Use a system-only search path so package scripts don't run user-installed tools:

```sh
docker exec -u 0 -w / -e PATH=/usr/sbin:/usr/bin:/sbin:/bin ai-toolbox sh -c \
  'apt-get update -o APT::Update::Error-Mode=any && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends pandoc' &&
docker exec ai-toolbox pandoc --version
```

The image uses a [BuildKit cache mount](https://docs.docker.com/build/cache/optimize/)
for the apt index, so always update it before installing at runtime. Coordinate
system installs across clients. Package installers can execute code; use trusted
sources and never pipe downloads into a root shell. If you haven't authorized
agents to run container-root installs, remove that instruction below and run
the install yourself. `-u 0` is not an apt-only permission.

## Example `AGENTS.md`

Copy this into the instruction file each client actually reads. This repository
doesn't change your global settings. Adjust the context, checkout path and
root-install permissions to match your setup.

```markdown
## Shared AI toolbox

- For general-purpose tools, experiments and document processing, use the
  running `ai-toolbox` container. Never install tools on the host. Keep using
  each project's documented runtime for project dependencies and tests.
- Use the approved local Docker context (`--context default` on every Docker
  call). Before transferring data or installing, verify that
  `docker compose -f ~/code/ai-toolbox/compose.yaml ps -q toolbox` returns
  the same nonempty ID as `docker inspect -f '{{.Id}}' ai-toolbox`.
  Stop on mismatch or error.
- Run `docker exec ai-toolbox <command>`. For shell syntax, use
  `docker exec ai-toolbox sh -c '...'`. If the toolbox is unavailable, ask
  me to start it. Do not start, rebuild, reset or reconfigure containers.
- Create a job directory with `docker exec ai-toolbox mktemp -d /workspace/job.XXXXXXXX`.
  Save the returned absolute path and use `docker exec -w <path> ai-toolbox ...`
  on subsequent calls. Do not assume shell variables persist across calls.
- Transfer only approved inputs. Use `docker exec -i` with stdin for uploads
  and stdout for results. Confirm before overwriting host files. Never send
  credentials, .env files, SSH keys or entire repositories to the toolbox.
- Reuse installed tools. Install Python dependencies in a job-local venv
  and npm packages locally. For missing Debian packages only, use
  `docker exec -u 0 -w / -e PATH=/usr/sbin:/usr/bin:/sbin:/bin ai-toolbox sh -c 'apt-get update -o APT::Update::Error-Mode=any && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends PACKAGE'`.
  Replace PACKAGE with a trusted package name. Run tasks as the default user.
  Coordinate installs. On lock contention, retry once after the other install
  finishes; never remove a package manager lock.
- Do not mount host paths, access the Docker socket inside the toolbox,
  inspect other jobs, contact private services or upload user data externally.
  Remove only your own temporary files after delivering requested outputs.
```

## Limits and lifecycle

- Compose sets [resource limits](https://docs.docker.com/engine/containers/resource_constraints/)
  of 1 CPU, 8 GiB RAM, no additional swap and 512 processes. Set `TOOLBOX_CPUS=4`
  in a local `.env` before first setup for a daemon with at least four CPUs.
  Enforcement depends on host cgroups. Log rotation does **not** limit workspace or
  package disk usage. Check `docker ps -s --filter name=ai-toolbox`.
- Compose uses an init process to reap orphaned children and drops `NET_RAW`.
  It publishes no ports and mounts no host paths or Docker socket. It does not
  set `no-new-privileges`: with snap-packaged Docker, AppArmor then blocks the
  container from starting (`exec /sbin/docker-init: operation not permitted`).
  Setuid programs in the container can therefore gain container root. If your
  Docker is not the snap package, you can add `no-new-privileges:true` under
  `security_opt`. Prefer [rootless Docker](https://docs.docker.com/engine/security/rootless/)
  where practical. Containers still share the host kernel.
- The default [Compose network](https://docs.docker.com/compose/how-tos/networking/)
  allows outbound traffic for package downloads. This is **not** a LAN or VPN
  firewall. For offline execution, add `network_mode: none` under `toolbox`
  before creating it. Runtime downloads will no longer work.
- `docker compose stop` and `docker compose start` preserve installed tools
  and files, not running jobs. **Removing or recreating the container loses
  both tools and files.** There are no persistent volumes. Wait for all clients
  to finish, save results and put repeatable dependencies in
  the Dockerfile. The base tag and Debian packages track updates rather than
  pinning a byte-for-byte build. To deliberately refresh after exporting results:

  ```sh
  docker compose build --pull --no-cache
  docker compose up -d --force-recreate
  ```
