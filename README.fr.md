<p align="center">
  <img src="./AirBattery/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="" width="128" height="128"/>
</p>

# AirBattery Plus Glass

[English](README.md) · [简体中文](README_zh.md) · Français

Consultez les niveaux de batterie dans la barre des menus, le Dock et les widgets du Mac. Cette version propose un **fond en verre pour les quatre types de widgets**, sans modifier le style des icônes ni celui des autres widgets. Les jauges gardent leurs couleurs en mode pleine couleur.

Ce dépôt reprend [AirBattery Plus](https://github.com/MsieurPafi/AirBattery-Plus) de MsieurPafi, basé sur [AirBattery](https://github.com/lihaoyun6/AirBattery) de lihaoyun6, et certains correctifs de la [version communautaire 1.6.5 de Callie](https://github.com/callieskye/Air-Battery).

## Télécharger la préversion

**AirBattery Plus Glass 1.14.3 (build 1168), pour Mac avec puce Apple uniquement.** [Télécharger le DMG](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg) · [Notes de version](https://github.com/azir12345/AirBattery/releases/tag/v1.14.3-glass.1) · [Somme SHA-256](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg.sha256) · [Code source correspondant](https://github.com/azir12345/AirBattery/tree/v1.14.3-glass.1)

Ouvrez le DMG et glissez l’app dans Applications. Cette préversion est signée ad hoc et **n’a pas été notariée par Apple**. Gatekeeper peut bloquer son premier lancement. Elle utilise un identifiant distinct et ne reçoit pas les mises à jour automatiques du projet amont.

Le DMG inclut les widgets Liquid Glass (testés sur macOS 27.3), des icônes améliorées, la gestion des doublons et le suivi de la batterie des appareils Android. Lancez KDE Connect sur Android, puis ouvrez **Réglages → Android** dans Plus et confirmez le même code sur les deux appareils, sur le même réseau local. KDE Connect n’est pas nécessaire sur le Mac. L’éclair indique une alimentation externe, pas forcément une recharge en cours.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./img/preview_dark.png">
    <img alt="Aperçu de l’interface d’AirBattery Plus en amont" src="./img/preview.png" width="840"/>
  </picture>
  <br><em>Aperçu d’AirBattery Plus en amont, sans le fond en verre facultatif.</em>
</p>

## Nouveautés

- **Réglages → Android** : associez un appareil via KDE Connect. [Configuration et limites](docs/dev/ANDROID-BATTERY.md).
- **Général → Alertes de batterie faible** : activez une alerte par défaut pour les accessoires locaux. Le seuil initial est de 20 %. Les règles par appareil restent prioritaires.
- **Plus (⋯)** sur la ligne d’un appareil : copiez son nom ou son identifiant, ou coupez les alertes de batterie faible sans couper celles de fin de charge.
- **Proximité** : affichez les deux écouteurs séparément, même si leurs niveaux sont identiques.
- **Barre des menus et Dock** : remplacez le pourcentage des appareils épinglés par une jauge.

Une lecture Bluetooth incomplète ne donne plus un faux 0 %. Les connexions BLE temporaires sont libérées après lecture. Quand les deux connexions sont disponibles, la lecture par USB a priorité sur le Wi-Fi. Voir les [notes de portage](docs/dev/CALLIE-165-PORT.md).

## Compiler cette version

L’app cible **macOS 12 ou plus récent**. Les [versions publiées en amont](https://github.com/MsieurPafi/AirBattery-Plus/releases) et le flux de mise à jour Sparkle concernent AirBattery Plus, pas ce dépôt. Une mise à jour en amont peut remplacer ces modifications dans une copie compilée à partir de `main`. Le DMG ci-dessus n’est pas concerné.

```bash
git clone https://github.com/azir12345/AirBattery.git
cd AirBattery
```

**Version standard :** ouvrez `AirBattery.xcodeproj` dans une version récente de Xcode, choisissez votre équipe de signature pour l’app, l’utilitaire de démarrage et le widget, puis compilez le schéma **AirBattery**. Le fond des widgets reste celui d’origine. Consultez les [notes de compilation](CONTRIBUTING.md#build-the-app) si Plus est déjà installé.

**Fond en verre facultatif :** testé sur **macOS 27.3**. Nécessite macOS 27 ou plus récent et un SDK compatible. À la racine du dépôt :

```bash
python3 widget/build-glass.py /tmp/AirBatteryGlassRelease
```

Résultat : `/tmp/AirBatteryGlassRelease/Build/Products/Release/AirBattery Plus.app`

Le [script](widget/build-glass.py) définit `AIRBATTERY_WIDGET_GLASS` et compile une version Release **non signée**, sans l’installer ni modifier Xcode. L’app et son extension doivent être signées pour tester le widget sur le bureau.

> [!WARNING]
> Cette variante utilise des API non publiques de WidgetKit et ne convient pas à l’App Store. Le script s’arrête si les symboles manquent dans le SDK. Sur un système antérieur à macOS 27 ou si les [contrôles à l’exécution](widget/widgetBundle.swift) échouent, le fond d’origine reste en place. Une évolution de macOS peut casser l’effet.

Pour vérifier les scripts et la logique, lancez `bash scripts/ci-checks.sh` puis `swift test`. Ces tests ne vérifient pas le rendu ni les appareils réels.

## Utilisation

L’app suit la batterie du MacBook et des accessoires Bluetooth, dont les AirPods et les appareils Magic. Un iPhone ou un iPad peut être lu en USB, en Wi-Fi ou par Bluetooth après autorisation. L’Apple Watch nécessite un iPhone jumelé connecté en USB ou en Wi-Fi. Voir les [appareils pris en charge](docs/guide/fr/devices.md).

**Nearcast** chiffre les échanges entre vos Mac sur le réseau local. L’outil **`abtp`** permet d’exporter les données en JSON ou CSV. Le [guide](docs/guide/fr/README.md), les [notes de confidentialité](docs/guide/fr/permissions-privacy.md), le [journal des modifications](CHANGELOG.md) et les [consignes de contribution](CONTRIBUTING.md) décrivent AirBattery Plus en amont.

## Crédits

**[AirBattery](https://github.com/lihaoyun6/AirBattery)**, de [@lihaoyun6](https://github.com/lihaoyun6), est l'app d'origine sur laquelle repose ce fork ([page d'accueil](https://lihaoyun6.github.io/airbattery/)). Son auteur accepte les dons :

<img src="./img/donate.png" width="250"/>

Contributions reprises du projet d'origine et de sa communauté :
- [#216](https://github.com/lihaoyun6/AirBattery/pull/216) de [@R0cketBean](https://github.com/R0cketBean) : correctif d'un plantage à la sortie de veille.
- [#214](https://github.com/lihaoyun6/AirBattery/pull/214) de [@Moyuin-aka](https://github.com/Moyuin-aka) : connexions Bluetooth limitées aux iPhone et iPad que vous autorisez.
- [#161](https://github.com/lihaoyun6/AirBattery/pull/161), [#162](https://github.com/lihaoyun6/AirBattery/pull/162), [#163](https://github.com/lihaoyun6/AirBattery/pull/163) de [@barkleesanders](https://github.com/barkleesanders) et [#177](https://github.com/lihaoyun6/AirBattery/pull/177) de [@leo1425](https://github.com/leo1425), fusionnées dans l'original après la 1.6.3 mais jamais publiées.
- [@callieskye](https://github.com/callieskye) ([Air-Battery](https://github.com/callieskye/Air-Battery), version communautaire 1.6.5) : de nombreux correctifs, repris un par un (détails dans [docs/dev/UPSTREAM.md](./docs/dev/UPSTREAM.md), en français).

Bibliothèques et outils :
- [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice) @libimobiledevice : les outils qui lisent l'iPhone, l'iPad et l'Apple Watch sont compilés à partir de libimobiledevice 1.4.0 et de ses bibliothèques associées par [`scripts/build-libimobiledevice.sh`](./scripts/build-libimobiledevice.sh). Leurs licences sont dans `AirBattery/libimobiledevice/licenses/`.
- [comptest](https://gist.github.com/nikias/ebc6e975dc908f3741af0f789c5b1088) @nikias : l'outil qui lit l'Apple Watch est compilé à partir de ce code, avec un correctif de plantage ([`scripts/libimobiledevice/comptest.c`](./scripts/libimobiledevice/comptest.c)).
- [MultipeerKit](https://github.com/insidegui/MultipeerKit) @insidegui : communication entre Mac sur le réseau local (Nearcast).
- [swift-argument-parser](https://github.com/apple/swift-argument-parser) @apple : l'outil en ligne de commande `abtp`.

Le projet d'origine indique qu'une partie de son code a été générée ou remaniée par [ChatGPT](https://chat.openai.com).

## Licence

[AGPL-3.0](./LICENSE), comme l'original. Si vous redistribuez AirBattery Plus ou une version modifiée, son code source doit être disponible sous la même licence.
