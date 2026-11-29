# notchd

*Um daemon que mora no notch, como o `launchd` e o `sshd`.*

Transforma o notch do MacBook numa ilha com widgets. Passe o mouse no notch e ele se abre com o que você escolher: hábitos do dia, agenda, pomodoro, Spotify, o limite de uso do Claude e mais. Enquanto o Claude Code trabalha, um bichinho fica pendurado no notch e te cutuca quando ele termina.

App nativo para macOS, feito em SwiftUI. É um projeto pessoal, de código aberto e grátis.

![Ilha aberta com os widgets de hoje, hábitos e agenda](docs/ilha-aberta.png)

> *In English:* a SwiftUI app that turns the MacBook notch into a hover-to-expand island with widgets (habits, schedule, pomodoro, Spotify, Claude usage limits). A pixel-art buddy hangs from the notch while Claude Code is working and pokes you when it's done. The UI is in Brazilian Portuguese. Build instructions are below.

## O que tem

- **Ilha que abre ao passar o mouse.** Ela abre com mola e fecha sozinha. Fechada, pode mostrar um resumo ao lado do notch, como os hábitos do dia e quantos dias faltam para a prova.
- **Widgets**, até 4 de cada vez:
  - **Hoje e prova:** a data de hoje e os dias até uma prova.
  - **Hábitos:** a lista do dia, para marcar.
  - **Semana:** os hábitos feitos nos últimos 7 dias.
  - **Agenda:** o bloco de agora e o próximo.
  - **Relógio:** a hora e quanto do dia já passou.
  - **Pomodoro:** timer de foco e pausas, com o tempo aparecendo na ilha fechada.
  - **Claude:** o limite de uso do plano, na janela de 5 h e na semana.
  - **Tocando agora:** a música do Spotify, com capa e controles.
  - **Nota** e **Contagem:** pode haver mais de uma de cada.
- **Editor de arrastar.**
  - Arraste os cards da galeria para a ilha.
  - Na ilha, arraste para os lados para reordenar, ou para baixo para tirar. Ao tirar, aparecem pílulas para trocar por outro widget.
  - Clique num widget para ver os ajustes dele.
- **Bichinho do Claude.** Ele fica pendurado no notch enquanto o Claude Code trabalha:
  - lâmpada quando está pensando;
  - capacete e picareta quando roda ferramentas;
  - balão quando está escrevendo.

  Quando o Claude termina, ele te cutuca. Também dá para deixar o bichinho aparecer só nesses avisos.
- **Avisos.** A ilha avisa quando muda o bloco da agenda, quando você completa o dia e quando o Claude termina a vez ou se aproxima do limite.

![Widgets: semana, pomodoro, limite do Claude e contagem](docs/widgets.png)

![Spotify: capa e equalizador na ilha fechada, e o widget](docs/spotify.png)

![O bichinho do Claude trabalhando e escrevendo](docs/bichinho.png)

## Instalar

Precisa de **macOS 14 (Sonoma) ou mais novo** e do **Xcode 15 ou mais novo**. Fica melhor num MacBook com notch, mas funciona em qualquer Mac: sem notch, ela vira uma pílula no topo da tela.

```bash
git clone https://github.com/VitoorMF/notchd.git
cd notchd
xcodebuild -project NotchFerias.xcodeproj -scheme NotchFerias -configuration Release -derivedDataPath build build
open build/Build/Products/Release/NotchFerias.app
```

Outra opção é abrir `NotchFerias.xcodeproj` no Xcode e apertar ⌘R.

O app fica só na barra de menus, no ícone de sol, e não aparece no Dock. Pelo menu dá para:
- abrir o editor (⌘,);
- ligar "Abrir ao iniciar o Mac";
- encontrar o arquivo de dados.

Para tê-lo sempre à mão, copie o `NotchFerias.app` para `/Aplicativos`.

> **Por que compilar?** O app não é assinado nem notarizado pela Apple, porque isso exige uma conta de desenvolvedor paga. Compilado na sua máquina, ele abre direto. Se você baixar um `.app` pronto de outra pessoa, o macOS vai bloquear. Aí é preciso ir em **Ajustes do Sistema › Privacidade e Segurança** e clicar em **Abrir mesmo assim**.

## Privacidade e permissões

Tudo roda no seu Mac. Não há servidor próprio, conta nem coleta de dados.

- **Seus dados** (hábitos, agenda, datas e widgets) ficam em `~/Library/Application Support/NotchFerias/dados.json`.
- **Spotify.**
  - O app conversa com o app do Spotify via AppleScript, por isso o macOS pede permissão de **Automação** uma vez.
  - Ele só faz isso com o widget na ilha e nunca abre o Spotify sozinho.
  - A capa da música é baixada do servidor de imagens do Spotify.
  - O player do navegador não aparece.
- **Claude.**
  - **Fim da vez e bichinho:** o app lê os registros locais do Claude Code, em `~/.claude/projects`, para saber quando uma sessão está pensando, trabalhando ou terminou. Nada disso sai do Mac.
  - **Widget de limite:** o app usa o login do próprio Claude Code, guardado no Keychain como `Claude Code-credentials`. Com ele, consulta o uso do plano em `api.anthropic.com`.
  - **Renovação do login:** quando o login expira, o app o renova em `platform.claude.com` e grava o login novo no mesmo item do Keychain, como o Claude Code faria.
  - **Para onde vai o token:** ele só é enviado a esses dois endereços da Anthropic e nunca é registrado em log nem guardado em outro lugar.
  - **Endpoint não oficial:** o endpoint de uso não é documentado publicamente e pode mudar, e aí o widget para de funcionar.
  - **Pedido de acesso:** na primeira vez, o macOS pergunta se o app pode acessar esse item do Keychain.

## Para desenvolver

O código está em `NotchFerias/`:

| Arquivo | O que tem |
|---|---|
| `NotchFeriasApp.swift` | App, menu, painel e ligações entre as partes |
| `IslandModel.swift` | Estados da ilha (fechada, aviso, aberta) e geometria do notch |
| `IslandView.swift` | Desenho da ilha, animações, arrastar widgets |
| `Widgets.swift`, `Pomodoro.swift`, `Spotify.swift` | Widgets |
| `ClaudeMonitor.swift` | Limite de uso e atividade do Claude Code |
| `Mascots.swift` | O bichinho em pixel art e o confete |
| `EditorView.swift` | Janela de edição |
| `RoutineStore.swift`, `Models.swift` | Dados, rotina do dia e avisos |

Opções úteis para testar, rodando o executável em `NotchFerias.app/Contents/MacOS/NotchFerias`:

| Opção | O que faz |
|---|---|
| `--snapshot arquivo.png` | Desenha os estados da ilha e dos widgets numa imagem e sai |
| `--demo-alert claude` | Passa o bichinho por todos os humores |
| `--demo-alert confetti` | Mostra o aviso de dia completo |
| `--dump-editor arquivo.png geral` | Salva a janela do editor; também aceita `tipo:habits` ou `vaga:0` |
| `--claude-print` | Mostra no terminal o limite e a atividade lidos do Claude |

## Aviso

Projeto pessoal, sem vínculo com a Apple, a Anthropic ou o Spotify. "Claude" é marca da Anthropic e "Spotify" é marca da Spotify AB. As logos aparecem só para indicar as integrações.

## Licença

[MIT](LICENSE)
