# sampan

[English version](README.md)

Быстрый Docker без Docker Desktop, написан на [Blood](https://github.com/anomalyco/blood). Новая VM с Docker готова примерно за 5 секунд, в 4 раза быстрее Colima (замер на arm64 Mac, образ уже скачан).

sampan поднимает Linux VM через [Lima](https://lima-vm.io) и запускает в ней Docker или containerd. Работает на macOS и Linux.

## Установка

Нужны Lima и [Blood](https://github.com/anomalyco/blood) 0.0.26, а для Docker ещё и docker CLI.

```sh
blood build sampan.main -o sampan
```

## Использование

```sh
./sampan start
docker --context sampan run --rm hello-world
```

Остальные команды:

```sh
./sampan status    # в каком состоянии VM
./sampan ssh       # зайти в VM
./sampan stop      # остановить
./sampan delete    # удалить вместе с диском, образами и контейнерами
```

Чтобы папка с компьютера была видна в VM, укажите её при запуске. По умолчанию она только для чтения, с `:w` можно и писать. Чтобы поменять папки, сначала остановите VM.

```sh
./sampan start --mount ~/projects:w
```

### containerd

По умолчанию ставится Docker. Чтобы вместо него получить containerd с [nerdctl](https://github.com/containerd/nerdctl), укажите это при создании VM:

```sh
./sampan start --runtime containerd
./sampan nerdctl run --rm hello-world
```

`nerdctl` работает внутри VM от root, поэтому видит только те папки компьютера, что переданы через `--mount`. Runtime у VM не меняется. Чтобы выбрать другой, сначала выполните `./sampan delete`: вместе с VM удалятся образы и контейнеры.

## Полезно знать

При первом запуске скачивается образ диска: около 300 МБ для Docker и 450 МБ для containerd. Готовые образы есть только для arm64. На x86_64 sampan должен сам собрать образ с Docker, а containerd поставит Lima, но это пока не проверялось.

Всё хранится в `~/.sampan`, другое место задаётся через `SAMPAN_HOME`.

## Лицензия

[MIT](LICENSE)
