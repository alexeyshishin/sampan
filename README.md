# runb

[Русская версия](README_RUS.md)

Fast Docker without Docker Desktop, written in [Blood](https://github.com/anomalyco/blood). A new VM is ready in about 5 seconds, 4 times faster than Colima (measured on an arm64 Mac, image already downloaded).

runb starts a Linux VM with [Lima](https://lima-vm.io) and runs Docker in it. Works on macOS and Linux.

## Install

You need Lima, the docker CLI and [Blood](https://github.com/anomalyco/blood) 0.0.26.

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

## Good to know

The first start downloads a disk image, about 525 MB. A ready image exists for arm64 only. On x86_64 runb should build one itself, but this is not tested yet.

Everything is stored in `~/.runb`, set `RUNB_HOME` to move it.

## License

[MIT](LICENSE)
