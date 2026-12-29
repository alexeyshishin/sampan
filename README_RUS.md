# runb

[English version](README.md)

Быстрый Docker без Docker Desktop, написан на [Blood](https://github.com/anomalyco/blood). Новая VM готова примерно за 5 секунд, в 4 раза быстрее Colima (замер на arm64 Mac, образ уже скачан).

runb поднимает Linux VM через [Lima](https://lima-vm.io) и запускает в ней Docker. Работает на macOS и Linux.

## Установка

Нужны Lima, docker CLI и [Blood](https://github.com/anomalyco/blood) 0.0.26.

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

## Полезно знать

При первом запуске скачивается образ диска, около 525 МБ. Готовый образ есть только для arm64. На x86_64 runb должен собрать его сам, но это пока не проверялось.

Всё хранится в `~/.runb`, другое место задаётся через `RUNB_HOME`.

## Лицензия

[MIT](LICENSE)
