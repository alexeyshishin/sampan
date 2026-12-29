# runb

[Русская версия](README_RUS.md)

Fast Docker without Docker Desktop, written in [Blood](https://github.com/anomalyco/blood). A new Docker VM is ready in about 5 seconds, 4 times faster than Colima (measured on an arm64 Mac, image already downloaded).

runb starts a Linux VM with [Lima](https://lima-vm.io) and runs Docker or containerd in it. Works on macOS and Linux.

## Install

You need Lima and [Blood](https://github.com/anomalyco/blood) 0.0.26, plus the docker CLI for the Docker runtime.

```sh
blood build runb.main -o runb
```

## Usage

```sh
./runb start
docker --context runb run --rm hello-world
```

Other commands:

```sh
./runb status    # show the VM state
./runb ssh       # open a shell in the VM
./runb stop      # stop the VM
./runb delete    # delete it with its disk, images and containers
```

To see a host folder inside the VM, pass it on start. It is read-only by default, add `:w` to allow writing. Stop the VM before changing folders.

```sh
./runb start --mount ~/projects:w
```

### containerd

Docker is the default. To get containerd with [nerdctl](https://github.com/containerd/nerdctl) instead, name it when the VM is created:

```sh
./runb start --runtime containerd
./runb nerdctl run --rm hello-world
```

`nerdctl` runs as root inside the VM, so it sees only the host folders passed with `--mount`. A VM keeps its runtime. To change it, run `./runb delete` first, which also deletes the images and containers.

## Good to know

With Docker, the first start downloads a disk image, about 525 MB. A ready image exists for arm64 only. On x86_64 runb should build one itself, but this is not tested yet. With containerd, the first start downloads Ubuntu and nerdctl, about 1.2 GB on arm64.

Everything is stored in `~/.runb`, set `RUNB_HOME` to move it.

## License

[MIT](LICENSE)
