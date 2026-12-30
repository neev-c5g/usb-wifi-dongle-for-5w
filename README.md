# USB Wi-Fi 동글 드라이버 for 5W

Wi-Fi가 없는 Gen5W 내비게이션에서 외장 USB Wi-Fi 동글을 쓰기 위한 NEMESIS 패키지입니다. 단풍과 함께 무선 카플레이 · 안드로이드 오토를 쓸 때 설치합니다. 꽂힌 동글에 맞는 드라이버를 알아서 올립니다.

- **설치 파일**: [릴리스](https://github.com/neev-c5g/usb-wifi-dongle-for-5w/releases/latest)
- **폰 프로젝션 안내**: <https://neev-c5g.github.io/new-gen-theme-for-5w/dongle.html>

## 지원하는 동글

| 칩 | 드라이버 |
| --- | --- |
| RTL8812BU / RTL8822BU | 88x2bu |
| RTL8812AU | 8812au |
| RTL8831BU / RTL8851BU | 8851bu |

RTL8812, RTL8831, RTL8851 드라이버가 포함되어 있으며, RTL8812(BU)에서만 작동을 확인했습니다.
작동 여부를 [이슈](https://github.com/neev-c5g/usb-wifi-dongle-for-5w/issues)에 남겨 주세요. 동글 이름과 차종을 함께 적어 주시면 도움이 됩니다.

## 설치

**설치 필요조건 (작동이 확인된 환경):** NEEV NEMESIS 1.18.0. 다른 NEMESIS 버전에서는 100% 호환을 보장하지 않습니다.

1. USB용 압축 파일을 풀어, 나온 파일을 USB(FAT32)의 맨 위에 넣습니다. `packages` 안의 zip은 풀지 않습니다.
2. P단에서 시동을 켠 채 USB를 꽂고, NEMESIS가 물으면 설치합니다.
3. USB를 빼고 동글을 꽂은 뒤 재부팅합니다.

단풍이나 테마보다 먼저 설치해도, 나중에 설치해도 됩니다. 이전 버전 위에 그대로 설치할 수 있습니다. 다른 칩의 동글로 바꿨다면 한 번 재부팅합니다.

**설치로 인해 발생되는 모든 문제 및 책임은 사용자에게 있습니다.**

## 라이선스

드라이버는 Realtek의 GPL-2.0 소스를 이 차량의 커널에 맞춰 빌드한 것이고, 이 저장소의 나머지도 [GPL-2.0](LICENSE)입니다. 드라이버 소스의 출처와 버전은 [NOTICE.txt](NOTICE.txt)에, 고친 내용은 [drivers/patches](drivers/patches)에 있습니다. 전체 소스는 릴리스에 함께 올립니다.
