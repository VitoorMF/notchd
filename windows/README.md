# notchd-win

Port para Windows do [notchd](https://github.com/VitoorMF/notchd) (MIT). O PC não tem notch, então a ilha fica no topo central da tela: passe o mouse nela e ela abre com seus widgets.

## Rodar

```powershell
npm install
npm start
```

- Ícone na bandeja do sistema: **Editar widgets…**, **Iniciar com o Windows**, **Sair**.
- Dois cliques na ilha aberta também abrem o editor.
- Os dados ficam em `%APPDATA%\notchd-win\dados.json`, no mesmo formato do original.

## Widgets

Rumo a…, Hábitos, Semana, Agenda, Relógio, Pomodoro, **IAs** (Claude, Codex e Gemini), Tocando agora (Spotify), Água, Nota e Contagem. A ilha mostra até 4 ao mesmo tempo.

### IAs: uso dos limites

Uma linha por IA, com o limite mais apertado em destaque, a barra e quando renova. Só leitura das sessões que já existem no PC; tokens só vão para o servidor do próprio provedor.

| IA | De onde vem o login | Consulta |
|---|---|---|
| Claude | `~/.claude/.credentials.json` (Claude Code) | `api.anthropic.com/api/oauth/usage`, renova o token se vencer |
| Codex | `~/.codex/auth.json` (Codex CLI) | `chatgpt.com/backend-api/wham/usage` (janela 5 h / dia / semana / mês) |
| Gemini | Gerenciador de Credenciais do Windows, alvo `gemini:antigravity` (Antigravity CLI) | `cloudcode-pa.googleapis.com/v1internal:loadCodeAssist` + `fetchAvailableModels` |

Detalhes do Gemini:
- A credencial é lida por `src/wincred.ps1` (CredRead). Nada é gravado de volta.
- O servidor só aceita o pedido com um `User-Agent` do Antigravity; sem isso, responde `UNSUPPORTED_CLIENT` / 403.
- Se o token vencer, ele é renovado **só em memória** com o cliente OAuth do `agy.exe` instalado (lido do binário em tempo de execução; nenhum segredo fica no código).
- A cota é agrupada: todos os modelos Gemini dividem uma, os Claude do Antigravity outra.

### Tocando agora

- Lê título, artista, posição, duração e capa pelo SMTC do Windows (`src/media.ps1`, processo PowerShell persistente), não só do Spotify.
- Barra de progresso com a capa real e cor de destaque extraída dela.
- Play com o Spotify fechado: abre minimizado e começa a tocar.
- **Volume do PC** num anel em volta do botão de play: arraste, use a roda do mouse, clique direito para mudo (`src/volume.ps1`, Core Audio).

## Editor

- Barra de título própria, prévia da ilha no tamanho real (escalada), sem rolagem.
- Biblioteca de widgets à esquerda; abas e formulários à direita.
- Arrastar e soltar com animação: da biblioteca para a ilha insere ou troca, dentro da ilha reordena, arrastar para fora remove.

## Iniciar com o Windows

Pelo menu da bandeja (**Iniciar com o Windows**), que grava em `HKCUSoftwareMicrosoftWindowsCurrentVersionRun`.

## Diferenças em relação ao macOS

| Original | Aqui |
|---|---|
| Notch do MacBook | Pílula no topo central da tela principal |
| SwiftUI | Electron (HTML/CSS/JS) |
| Só Claude | Claude, Codex e Gemini no mesmo card |
| Spotify via AppleScript | SMTC do Windows + controle de volume do sistema |
| Eventos do Calendário do macOS | Ainda não tem (só a rotina) |
| Hook de permissão do Claude Code | Ainda não tem (a espera é detectada só por AskUserQuestion/ExitPlanMode) |
| Português e inglês | Só português |
