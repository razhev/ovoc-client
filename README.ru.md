<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="Иконка OVoC Client">
</p>

# OVoC Client

[English](README.md) · Русский

[![CI](https://github.com/razhev/ovoc-client/actions/workflows/ci.yml/badge.svg)](https://github.com/razhev/ovoc-client/actions/workflows/ci.yml)

Небольшое нативное приложение для iPhone, которое подключает телефон к вашему собственному
серверу OpenVPN over Cloak — например, поднятому через [AmneziaVPN](https://amnezia.org).
У приложения нет своих серверов, учётных записей и аналитики. Вы добавляете ключ, оно даёт
кнопку «Подключить».

Cloak заворачивает трафик OpenVPN в обычную с виду HTTPS-сессию, поэтому такое соединение
трудно отличить от визита на обычный сайт.

## Что умеет

- Импортирует ключ Amnezia `vpn://…` — вставкой или из файла. Ключ остаётся на телефоне,
  внутри VPN-конфигурации iOS.
- Подключается и отключается одной кнопкой и объясняет каждое состояние простыми словами.
- Хранит несколько ключей и позволяет переключаться между ними при отключённом VPN.
- В списке «Без VPN» 23 сервиса, в том числе ВкусВилл, Альфа-Банк, ВТБ, Авито, 2ГИС,
  Почта России и РЖД. Исключения по умолчанию выключены. Выбор общий для всех ключей.
- Показывает лог туннеля на отдельном экране и делится им в одно касание.
- Интерфейс — на русском и английском.

## Установка

Приложение раздаётся через TestFlight: [присоединиться к бете](https://testflight.apple.com/join/KMXkHFyz).
Нужен iPhone с iOS 16 или новее и приложение TestFlight. Текущая сборка — [0.1.0 (18)](https://github.com/razhev/ovoc-client/releases/tag/v0.1.0-build18)
от 2027-01-02. История изменений есть в [CHANGELOG.md](CHANGELOG.md).

В App Store приложения нет. Правило 5.4 Apple допускает VPN-приложения только от организаций,
а российская витрина удаляет такие клиенты по требованию.

Ещё нужен сервер. Подойдёт любой сервер OpenVPN over Cloak; проще всего — свой AmneziaVPN
и ключ, экспортированный для протокола «OpenVPN over Cloak».

## Сборка из исходников

Понадобятся Mac с Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Go (нужную
версию 1.22.2 сборка закрепляет сама) и аккаунт Apple Developer — ради entitlement
Network Extension. В симуляторе VPN не работает, нужен iPhone по кабелю.

```bash
make framework   # собрать OpenVPNAdapter и Cloak из исходников с патчами проекта
make test        # юнит-тесты на Mac
make install     # подписанная сборка на подключённый iPhone
```

Полный список команд, устройство проекта и отладка на устройстве — в
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Как устроено

SwiftUI-приложение и одно расширение Network Extension. В расширении работает форк
OpenVPNAdapter от Amnezia с Cloak, скомпилированным внутрь как транспорт. Фреймворк
собирается здесь из исходников с несколькими патчами: готовый бинарь не записывал метку
подлинности GCM, и сервер отбрасывал каждый пакет.

Разбор ключа живёт в локальном Swift-пакете `ConfigKit`. Приложение превращает ключ в готовый
профиль OpenVPN и передаёт его расширению через VPN-конфигурацию; само расширение ничего
не разбирает.

## Документация

- [CHANGELOG.md](CHANGELOG.md) — изменения по сборкам.
- [PRIVACY.md](PRIVACY.md) — политика конфиденциальности, по-русски и по-английски.
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) — команды, архитектура, отладка на устройстве.
- [docs/DEVICE-TESTING.md](docs/DEVICE-TESTING.md) — проверка на iPhone, симптомы и что делать.
- [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md) — как сборка попадает в TestFlight.
- [docs/SERVICE-BYPASS-CATALOG.md](docs/SERVICE-BYPASS-CATALOG.md) — откуда взяты адреса для «Без VPN».
- [docs/history/](docs/history/README.md) — исходный план и как вышло на самом деле.

## Обратная связь

Если что-то не подключается — заведите [issue](https://github.com/razhev/ovoc-client/issues/new/choose)
и приложите файлы с экрана «Логи». В них есть адрес сервера, но никогда нет ключа; адрес можно
вырезать. Сам ключ `vpn://` никогда не вставляйте.

Правки через pull request приветствуются; [CONTRIBUTING.md](CONTRIBUTING.md#как-помочь-проекту)
объясняет, что вписывается в проект и как его собрать и проверить. Об уязвимостях сообщайте
закрыто, как описано в [SECURITY.md](SECURITY.md#политика-безопасности).

## Лицензия

GPL-3.0, текст — в [LICENSE](LICENSE). Внутри приложения — код OpenVPNAdapter и OpenVPN 3
под AGPL-3.0 и код Cloak под GPL-3.0; полный список компонентов — в
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

OpenVPN® — зарегистрированный товарный знак OpenVPN Inc. OVoC Client не связан с Amnezia
и OpenVPN Inc.
