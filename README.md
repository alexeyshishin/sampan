# sampan

[Русская версия](README_RUS.md)

Fast Docker without Docker Desktop, written in [Blood](https://github.com/anomalyco/blood). A new Docker VM is ready in about 7 seconds, 5 times faster than Colima (measured on an arm64 Mac, image already downloaded).

sampan starts a Linux VM with [Lima](https://lima-vm.io) and runs Docker or containerd in it. Works on macOS and Linux.

## Install

You need an Apple Silicon Mac with macOS 15 or later. Homebrew installs Lima and the docker CLI along with sampan.

```sh
brew install alexeyshishin/tap/sampan
```

To update, run `brew upgrade sampan`.

To build from source instead, for example on Linux, you need Lima, [Blood](https://github.com/anomalyco/blood) 0.0.26 and the docker CLI for the Docker runtime. `~/.local/bin` must be in your `PATH`.

```sh
mkdir -p ~/.local/bin
blood build sampan.main --release -o ~/.local/bin/sampan
```

## Usage

```sh
sampan start
docker --context sampan run --rm hello-world
```

Other commands:

```sh
sampan status    # show the VM state
sampan ssh       # open a shell in the VM
sampan stop      # stop the VM
sampan delete    # delete it with its disk, images and containers
```

To see a host folder inside the VM, pass it on start. It is read-only by default, add `:w` to allow writing. Stop the VM before changing folders.

```sh
sampan start --mount ~/projects:w
```

### containerd

Docker is the default. To get containerd with [nerdctl](https://github.com/containerd/nerdctl) instead, name it when the VM is created:

```sh
sampan start --runtime containerd
sampan nerdctl run --rm hello-world
```

`nerdctl` runs as root inside the VM, so it sees only the host folders passed with `--mount`. A VM keeps its runtime. To change it, run `sampan delete` first, which also deletes the images and containers.

## Good to know

The first start downloads a disk image, about 300 MB for Docker and 450 MB for containerd. Ready images exist for arm64 only. On x86_64, sampan should build the Docker image itself and let Lima install containerd, but neither is tested yet.

Everything is stored in `~/.sampan`, set `SAMPAN_HOME` to move it.

## License

[MIT](LICENSE)
