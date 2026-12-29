# sampan

[English version](README.md)

Быстрый Docker без Docker Desktop, написан на [Blood](https://github.com/anomalyco/blood). Новая VM с Docker готова примерно за 7 секунд, в 5 раз быстрее Colima (замер на arm64 Mac, образ уже скачан).

sampan поднимает Linux VM через [Lima](https://lima-vm.io) и запускает в ней Docker или containerd, а по запросу и Kubernetes. Работает на macOS и Linux.

## Установка

Нужен Mac на Apple Silicon с macOS 15 или новее. Homebrew вместе с sampan поставит Lima и docker CLI.

```sh
brew install alexeyshishin/tap/sampan
```

Чтобы обновить, выполните `brew upgrade sampan`.

Чтобы вместо этого собрать из исходников, например на Linux, нужны Lima, [Blood](https://github.com/anomalyco/blood) 0.0.26 и docker CLI для runtime Docker. `~/.local/bin` должен быть в `PATH`.

```sh
mkdir -p ~/.local/bin
blood build sampan.main --release -o ~/.local/bin/sampan
```

## Использование

```sh
sampan start
docker --context sampan run --rm hello-world
```

Остальные команды:

```sh
sampan status    # в каком состоянии VM
sampan ssh       # зайти в VM
sampan stop      # остановить
sampan delete    # удалить вместе с диском, образами и контейнерами
```

Чтобы папка с компьютера была видна в VM, укажите её при запуске. По умолчанию она только для чтения, с `:w` можно и писать. Чтобы поменять папки, сначала остановите VM.

```sh
sampan start --mount ~/projects:w
```

### containerd

По умолчанию ставится Docker. Чтобы вместо него получить containerd с [nerdctl](https://github.com/containerd/nerdctl), укажите это при создании VM:

```sh
sampan start --runtime containerd
sampan nerdctl run --rm hello-world
```

`nerdctl` работает внутри VM от root, поэтому видит только те папки компьютера, что переданы через `--mount`. Runtime у VM не меняется. Чтобы выбрать другой, сначала выполните `sampan delete`: вместе с VM удалятся образы и контейнеры.

### Kubernetes

Добавьте `--kubernetes`, чтобы получить [k3s](https://k3s.io) поверх Docker или containerd, на новой VM или на уже созданной. На компьютере нужен `kubectl`, на macOS `brew install kubectl`.

```sh
sampan start --kubernetes
kubectl --context sampan get nodes
```

Дальше обычный `sampan start` поднимает кластер снова. Текущий context в kubectl не меняется. Сервисы NodePort и LoadBalancer отвечают на `127.0.0.1` через несколько секунд после запуска. Traefik выключен.

Pod может запускать образы, которые вы собрали сами, с `imagePullPolicy: Never`. Для containerd собирайте их командой `sampan nerdctl -n k8s.io build`.

Команды, чтобы выключить Kubernetes, нет. `sampan delete` удаляет его вместе с VM и context `sampan`.

## Полезно знать

При первом запуске скачивается образ диска: около 300 МБ для Docker и 450 МБ для containerd. Готовые образы есть только для arm64. На x86_64 sampan должен сам собрать образ с Docker, а containerd поставит Lima, но это пока не проверялось.

Всё хранится в `~/.sampan`, другое место задаётся через `SAMPAN_HOME`.

## Лицензия

[MIT](LICENSE)
