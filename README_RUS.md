# runb

[English version](README.md)

Быстрый Docker без Docker Desktop, написан на [Blood](https://github.com/anomalyco/blood). Новая VM с Docker готова примерно за 5 секунд, в 4 раза быстрее Colima (замер на arm64 Mac, образ уже скачан).

runb поднимает Linux VM через [Lima](https://lima-vm.io) и запускает в ней Docker или containerd. Работает на macOS и Linux.

## Установка

Нужны Lima и [Blood](https://github.com/anomalyco/blood) 0.0.26, а для Docker ещё и docker CLI.

```sh
blood build runb.main -o runb
```

## Использование

```sh
./runb start
docker --context runb run --rm hello-world
```

Остальные команды:

```sh
./runb status    # в каком состоянии VM
./runb ssh       # зайти в VM
./runb stop      # остановить
./runb delete    # удалить вместе с диском, образами и контейнерами
```

Чтобы папка с компьютера была видна в VM, укажите её при запуске. По умолчанию она только для чтения, с `:w` можно и писать. Чтобы поменять папки, сначала остановите VM.

```sh
./runb start --mount ~/projects:w
```

### containerd

По умолчанию ставится Docker. Чтобы вместо него получить containerd с [nerdctl](https://github.com/containerd/nerdctl), укажите это при создании VM:

```sh
./runb start --runtime containerd
./runb nerdctl run --rm hello-world
```

`nerdctl` работает внутри VM от root, поэтому видит только те папки компьютера, что переданы через `--mount`. Runtime у VM не меняется. Чтобы выбрать другой, сначала выполните `./runb delete`: вместе с VM удалятся образы и контейнеры.

## Полезно знать

С Docker при первом запуске скачивается образ диска, около 525 МБ. Готовый образ есть только для arm64. На x86_64 runb должен собрать его сам, но это пока не проверялось. С containerd при первом запуске скачиваются Ubuntu и nerdctl, около 1,2 ГБ на arm64.

Всё хранится в `~/.runb`, другое место задаётся через `RUNB_HOME`.

## Лицензия

[MIT](LICENSE)
