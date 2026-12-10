<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/readme/hero-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="./assets/readme/hero-light.svg">
    <img src="./assets/readme/hero-light.svg" width="100%" alt="zellij-new-tab-next-to-current: 새 탭을 현재 탭 바로 오른쪽에 여는 Zellij 플러그인">
  </picture>
</p>

<p align="center"><a href="./README.md">English</a> · <strong>한국어</strong></p>

zellij-new-tab-next-to-current는 새 탭을 지금 보고 있는 탭 바로 오른쪽에 여는 [Zellij](https://zellij.dev/) 플러그인입니다. Zellij 기본 `NewTab` 액션은 새 탭을 항상 탭 바 맨 끝에 붙입니다.

```
Before: [A, B, C, D]       B focused
Alt+n
After:  [A, B, NEW, C, D]  NEW focused
```

> **Zellij 0.44 이상이 필요합니다.** 플러그인은 Zellij 0.44에서 추가된 `run_action()`으로 탭을 옮깁니다. 예전 버전을 빌드해 쓰고 있었다면 최신 코드를 받은 뒤 `just bi`를 실행하고, 새로 요청하는 권한을 허용하세요. 바뀐 내용은 [docs/patch-0.44.md](docs/patch-0.44.md)에 있습니다.

제가 매일 쓰는 플러그인이라 계속 관리하고 있습니다. 동작하지 않는 부분이 있으면 [이슈를 열어 주세요](https://github.com/vimkim/zellij-new-tab-next-to-current/issues). 빠르게 답하겠습니다.

## 동작 방식

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/readme/how-it-works-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="./assets/readme/how-it-works-light.svg">
    <img src="./assets/readme/how-it-works-light.svg" width="100%" alt="흐름도: Alt+n이나 zellij pipe가 new-tab-right 메시지를 보내면 플러그인이 조건을 확인하고 new_tab을 호출한다. Zellij가 맨 끝에 탭을 열고 TabUpdate를 보내면 플러그인이 run_action으로 탭을 왼쪽으로 N번 옮긴다">
  </picture>
</p>

플러그인은 백그라운드에서 `new-tab-right`라는 이름의 pipe 메시지를 기다립니다. 메시지가 오면 목표 위치를 현재 탭 위치 + 1로 기록하고 `new_tab()`을 호출합니다. Zellij는 맨 끝에 탭을 열고 `TabUpdate` 이벤트를 보냅니다. 그러면 플러그인이 `run_action()`으로 `MoveTab Left`를 보내 새 탭을 목표 위치까지 옮깁니다. 이동은 Zellij 안에서 한 번의 루프로 끝나고, 하위 프로세스는 띄우지 않습니다.

이미 다른 요청을 처리하는 중이거나 아직 권한을 허용하지 않았다면 플러그인은 요청을 무시합니다. 클라이언트가 다시 붙으면 Zellij에 플러그인 사본이 여러 개 남을 수 있고, 메시지는 모든 사본에 전달됩니다. 사본들은 플러그인 `/data` 디렉터리의 heartbeat 파일과 lock 파일을 함께 보고, 그중 하나만 탭을 엽니다. 5초 안에 새 탭이 보이지 않으면 플러그인은 대기 상태로 돌아갑니다.

## 빠른 시작

[Rust](https://rustup.rs/), [just](https://github.com/casey/just), Zellij 0.44 이상이 있어야 합니다.

```sh
git clone https://github.com/vimkim/zellij-new-tab-next-to-current.git
cd zellij-new-tab-next-to-current
just init
```

`just init`은 `wasm32-wasip1` 타깃을 추가하고, 플러그인을 빌드한 뒤 `zellij-new-tab-next-to-current.wasm`을 `~/.config/zellij/plugins/`에 복사합니다. Windows에서는 `%APPDATA%\zellij\plugins\`에 복사합니다. 다른 레시피는 `just --choose`로 메뉴에서 고르면 됩니다.

just 없이 설치하려면:

```sh
rustup target add wasm32-wasip1
cargo build --release
mkdir -p ~/.config/zellij/plugins
install -m 644 target/wasm32-wasip1/release/zellij-new-tab-next-to-current.wasm \
    ~/.config/zellij/plugins/
```

## 설정

`~/.config/zellij/config.kdl`에 아래 내용을 넣습니다. 같은 내용이 [config/new-tab-right.kdl](config/new-tab-right.kdl)에도 있습니다.

```kdl
// Pre-load the plugin at startup (runs in background, no visible pane)
load_plugins {
    "file:~/.config/zellij/plugins/zellij-new-tab-next-to-current.wasm"
}

keybinds {
    shared_except "locked" {
        bind "Alt n" {
            MessagePlugin "file:~/.config/zellij/plugins/zellij-new-tab-next-to-current.wasm" {
                name "new-tab-right"
                launch_new false
            }
        }
    }
}
```

Zellij를 다시 시작합니다. 처음 실행하면 Zellij가 `ReadApplicationState`, `ChangeApplicationState`, `RunActionsAsUser` 권한을 허용할지 묻습니다. 허용하면 플러그인 창은 스스로 숨습니다.

### 새 탭의 작업 디렉터리

KDL은 `$PWD`를 펼치지 못하기 때문에, 키 바인딩으로 연 새 탭은 세션 기본 작업 디렉터리에서 시작합니다. 현재 창의 디렉터리에서 새 탭을 열고 싶다면 셸 함수에서 `$PWD`를 pipe 페이로드로 보내세요.

> **참고:** 저는 Nushell을 매일 쓰고, Nushell에서는 이 방식이 잘 동작합니다. 아래 Bash와 Zsh 함수는 AI가 만든 것이고 테스트하지 않았습니다. 동작하지 않으면 [이슈를 열어 주세요](https://github.com/vimkim/zellij-new-tab-next-to-current/issues).

Bash(`~/.bashrc`)나 Zsh(`~/.zshrc`):

```bash
new-tab-right() {
    zellij pipe \
        --plugin 'file:~/.config/zellij/plugins/zellij-new-tab-next-to-current.wasm' \
        --name 'new-tab-right' \
        -- "$PWD"
}
```

셸에서 `new-tab-right`를 입력하거나 터미널 키에 바인딩하면 됩니다.

### 버전 맞추기

`Cargo.toml`의 `zellij-tile` 버전은 설치한 Zellij 버전과 같아야 합니다. 지금은 `zellij-tile = "0.44"`를 씁니다. 더 새로운 Zellij를 쓴다면 `Cargo.toml`에서 `zellij-tile`을 그 버전으로 바꾸고 다시 빌드하세요. Zellij 0.43 이하에는 `run_action()`이 없어서 지금 코드로는 빌드되지 않습니다.

## 개발

| 명령 | 하는 일 |
|---|---|
| `just test` | 호스트 타깃에서 라이브러리 단위 테스트 실행 |
| `just lint` | 모든 타깃에 clippy 실행 |
| `just fmt` / `just fmt-check` | 코드 포맷, 또는 포맷이 안 맞으면 실패 |
| `just check` | `wasm32-wasip1` 대상으로 타입 검사 |
| `just build` / `just build-debug` | 릴리스 또는 디버그 모드로 플러그인 빌드 |
| `just bi` | 릴리스 플러그인을 빌드하고 설치 |
| `just info` | 설치된 플러그인 파일 확인 |
| `just readme-diagrams` | `assets/readme/source/how-it-works.json`에서 동작 방식 SVG를 다시 생성 |

`wasm32-wasip1` 테스트 바이너리는 WASI 런타임 없이 실행할 수 없어서 `just test`는 호스트 타깃에서 돌립니다. 플러그인 본체에는 자동 테스트가 없습니다. 변경을 확인하려면 `just bi`를 실행하고 Zellij를 다시 시작한 뒤, 가운데 탭에서 Alt+n을 누르세요. 플러그인은 단계마다 `[new-tab-right]` 접두사를 붙여 Zellij 로그에 기록합니다. Linux에서는 `/tmp/zellij-*/zellij-log/zellij.log` 같은 경로에 있습니다.

`just readme-diagrams`를 돌리려면 Node.js와 archify 스킬이 있어야 합니다. 스킬이 `~/.claude/skills/archify`에 없으면 `ARCHIFY`를 지정하세요. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)에는 상태 머신, 조건 검사, 플러그인 사본 사이의 lock 동작이 코드 위치와 함께 정리되어 있습니다.

## 라이선스

[MIT](LICENSE)
