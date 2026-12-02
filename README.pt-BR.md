# notchd

[English](README.md) · **Português**

*Um daemon que mora no notch, como o `launchd` e o `sshd`.*

Transforma o notch do MacBook numa ilha com widgets. Passe o mouse no notch e ele se abre com o que você escolher: hábitos do dia, agenda, pomodoro, Spotify, o limite de uso do Claude e mais. Enquanto o Claude Code trabalha, um bichinho fica pendurado no notch e te cutuca quando ele termina.

App nativo para macOS, feito em SwiftUI. É um projeto pessoal, de código aberto e grátis. A interface vem em **português** e **inglês**, e segue o idioma do seu Mac. Para escolher você mesmo, abra os ajustes **Geral** do editor e use **Idioma**.

![O notchd em uso: a ilha abre, hábitos marcados, pomodoro, troca de música e o bichinho do Claude](docs/demo.gif)

## O que tem

- **Ilha que abre ao passar o mouse.** Ela abre com mola e fecha sozinha. Fechada, pode mostrar um resumo ao lado do notch, como os hábitos do dia e quantos dias faltam para um evento.
- **Widgets**, até 4 de cada vez:
  - **Rumo a…:** a data de hoje, os dias até um evento (prova, viagem, show…) e o andamento de um período, como as férias.
  - **Hábitos:** a lista do dia, para marcar.
  - **Semana:** os hábitos feitos nos últimos 7 dias.
  - **Agenda:** o bloco de agora e o próximo, juntando sua rotina com os eventos de hoje do Calendário do Mac. Entre um bloco e outro, mostra "Livre".
  - **Relógio:** a hora e quanto do dia já passou.
  - **Pomodoro:** timer de foco e pausas, com o tempo aparecendo na ilha fechada.
  - **Claude:** o limite de uso do plano, na janela de 5 h e na semana.
  - **Tocando agora:** a música do Spotify, com capa, controles e volume.
  - **Água:** os copos do dia, a meta e um lembrete para beber.
  - **Nota** e **Contagem:** pode haver mais de uma de cada.
- **Editor de arrastar.**
  - No topo fica a ilha de verdade; embaixo, uma bandeja com os widgets. Arraste um para a ilha para pôr ou para cima de outro para trocar.
  - Na ilha, arraste para os lados para reordenar, ou para baixo para tirar.
  - Com vaga livre na ilha, o **+** ao lado do botão de editar adiciona um widget ali mesmo, sem abrir o editor.
  - Clique num widget para abrir os ajustes dele, com a prévia ao vivo ao lado e um editor próprio para cada um: roletas no Pomodoro, uma régua de dias no Rumo a… e a linha do tempo na Agenda.
  - Datas e horas mudam rolando por cima (trackpad ou roda do mouse) ou arrastando para cima e para baixo.
- **Agenda como linha do tempo.**
  - Uma rotina para dias úteis e outra para o fim de semana.
  - Arraste um bloco para mudar a hora e puxe a borda de baixo para mudar a duração, de 15 em 15 minutos (com ⌥, de 5 em 5). Clique duas vezes num espaço vazio para criar um bloco ali.
  - Os blocos não precisam ficar colados: pode sobrar tempo livre entre eles.
- **Eventos do Calendário (Google, iCloud, Outlook…).**
  - O notchd lê o app Calendário do Mac, então serve qualquer conta que esteja nele. Para o Google Agenda, adicione a conta em **Ajustes do Sistema › Contas de Internet**.
  - Nos ajustes da Agenda, em **Agendas do Mac**, clique em **Conectar** e escolha quais agendas entram.
  - Os eventos de hoje aparecem no widget e numa coluna ao lado da linha do tempo, na cor de cada agenda. Clicar num evento abre o Calendário.
  - É só leitura: o notchd não cria nem muda eventos. Eventos de dia inteiro e cancelados ficam de fora.
- **Bichinho do Claude.** Ele fica pendurado no notch enquanto o Claude Code trabalha:
  - lâmpada quando está pensando;
  - capacete e picareta quando roda ferramentas;
  - balão quando está escrevendo.

  Quando o Claude termina, ele te cutuca, e levanta a mão quando o Claude faz uma pergunta ou pede permissão. Também dá para deixar o bichinho aparecer só nesses avisos.
- **Avisos.** A ilha avisa quando começa um bloco ou evento da agenda, quando você completa o dia e quando o Claude termina a vez, espera por você ou se aproxima do limite.

![Personalizando: tirar widgets da ilha e pôr outros pelo editor](docs/personalizar.gif)

![Ilha aberta com os widgets de hoje, hábitos e agenda](docs/ilha-aberta.png)

![Widgets: semana, pomodoro, limite do Claude e contagem](docs/widgets.png)

![Spotify: capa e equalizador na ilha fechada, e o widget](docs/spotify.png)

![O bichinho do Claude trabalhando e escrevendo](docs/bichinho.png)

## Instalar

Precisa de **macOS 14 (Sonoma) ou mais novo**. Fica melhor num MacBook com notch, mas funciona em qualquer Mac: sem notch, ela vira uma pílula no topo da tela.

### Baixar o app pronto

1. Baixe o zip do notchd na [última versão](https://github.com/VitoorMF/notchd/releases/latest) e descompacte.
2. Arraste o `notchd.app` para a pasta **Aplicativos** e abra.
3. O macOS vai bloquear na primeira vez, porque o app não é assinado nem notarizado pela Apple (isso exige uma conta de desenvolvedor paga). Vá em **Ajustes do Sistema › Privacidade e Segurança**, role até o aviso sobre o notchd e clique em **Abrir mesmo assim**.

### Ou compilar você mesmo

Precisa do **Xcode 16 ou mais novo**.

```bash
git clone https://github.com/VitoorMF/notchd.git
cd notchd
xcodebuild -project notchd.xcodeproj -scheme notchd -configuration Release -derivedDataPath build build
open build/Build/Products/Release/notchd.app
```

Outra opção é abrir `notchd.xcodeproj` no Xcode e apertar ⌘R. Compilado na sua máquina, o app abre direto, sem aviso do macOS.

### Usando

O app fica só na barra de menus, no ícone de sol, e não aparece no Dock. Pelo menu dá para:
- abrir o editor (⌘,);
- ligar "Abrir ao iniciar o Mac";
- encontrar o arquivo de dados;
- baixar uma versão nova, quando houver.

Se você compilou, copie o `notchd.app` para `/Aplicativos` para tê-lo sempre à mão.

## Privacidade e permissões

Tudo roda no seu Mac. Não há servidor próprio, conta nem coleta de dados.

- **Seus dados** (hábitos, agenda, datas e widgets) ficam em `~/Library/Application Support/notchd/dados.json`.
- **Versões novas.** Uma vez por dia o app pergunta ao GitHub (`api.github.com`) qual é a última versão publicada deste repositório. Não envia nada além do pedido e não baixa nem instala nada: só avisa na ilha e põe um item no menu que abre a página. Dá para desligar no menu, em **Avisar de versões novas**.
- **Calendário.**
  - Só é usado se você clicar em **Conectar** nos ajustes da Agenda. Aí o macOS pergunta uma vez se o notchd pode acessar o Calendário.
  - O app lê os eventos de hoje pelo EventKit, o mesmo que o app Calendário usa. A sincronização com o Google, o iCloud e outros fica com o próprio macOS: o notchd não faz login em nenhuma conta.
  - Nada é alterado nas agendas e nenhum evento é salvo no `dados.json`.
  - Para desligar, use o botão nos ajustes da Agenda ou tire o acesso em **Ajustes do Sistema › Privacidade e Segurança › Calendários**.
- **Spotify.**
  - O app conversa com o app do Spotify via AppleScript, por isso o macOS pede permissão de **Automação** uma vez.
  - Ele só faz isso com o widget na ilha e nunca abre o Spotify sozinho.
  - A capa da música é baixada do servidor de imagens do Spotify.
  - O player do navegador não aparece.
- **Claude.**
  - **Fim da vez e bichinho:** o app lê os registros locais do Claude Code, em `~/.claude/projects`, para saber quando uma sessão está pensando, trabalhando ou terminou. Nada disso sai do Mac.
  - **Widget de limite:** o app usa o login do próprio Claude Code, guardado no Keychain como `Claude Code-credentials`. Com ele, consulta o uso do plano em `api.anthropic.com`. Isso só acontece com **Limite de uso** ligado nos ajustes do Claude. Ele liga sozinho quando você põe o widget do Claude na ilha; desligado, o app não toca no Keychain e os avisos de limite não aparecem.
  - **Renovação do login:** quando o login expira, o app o renova em `platform.claude.com` e grava o login novo no mesmo item do Keychain, como o Claude Code faria.
  - **Para onde vai o token:** ele só é enviado a esses dois endereços da Anthropic e nunca é registrado em log nem guardado em outro lugar.
  - **Endpoint não oficial:** o endpoint de uso não é documentado publicamente e pode mudar, e aí o widget para de funcionar.
  - **Pedido de acesso:** na primeira vez que o limite é ligado, o macOS pergunta se o app pode acessar esse item do Keychain.
  - **Pedidos de permissão (opcional):** para avisar quando o Claude Code pede permissão, o notchd pode instalar um hook em `~/.claude/settings.json`, ligado nos ajustes do Claude. Ele guarda uma cópia do arquivo original, e desligar tira o hook. O hook só grava os avisos num arquivo local em `~/Library/Application Support/notchd/`.

## Desinstalar

1. Nos ajustes do Claude, desligue **Pedidos de permissão** (isso tira o hook de `~/.claude/settings.json`).
2. No menu do app, desligue **Abrir ao iniciar o Mac** e clique em **Sair**.
3. Apague o `notchd.app` e a pasta `~/Library/Application Support/notchd`.

## Para desenvolver

A assinatura padrão é ad-hoc, que compila em qualquer Mac. O porém é que, a cada recompilação, o macOS volta a pedir a senha para ler o login do Claude Code. Para evitar isso, crie um `Signing.local.xcconfig` com o seu certificado de desenvolvimento; o passo a passo está em [Signing.xcconfig](Signing.xcconfig).


O código está em `notchd/`:

| Arquivo | O que tem |
|---|---|
| `NotchdApp.swift` | App, menu, painel e ligações entre as partes |
| `IslandModel.swift` | Estados da ilha (fechada, aviso, aberta) e geometria do notch |
| `IslandView.swift` | Desenho da ilha, animações, arrastar widgets |
| `Widgets.swift`, `Pomodoro.swift`, `Spotify.swift` | Widgets |
| `CalendarSource.swift` | Eventos de hoje do Calendário do Mac (EventKit) |
| `ClaudeMonitor.swift`, `ClaudeHook.swift` | Limite de uso e atividade do Claude Code, e o hook de permissão |
| `Mascots.swift` | O bichinho em pixel art e o confete |
| `Updates.swift` | Aviso de versão nova, consultando as Releases do GitHub |
| `Demo.swift` | Modo de demonstração (`--demo`), para gravar vídeos |
| `L10n.swift`, `Localizable.xcstrings` | Idioma da interface e os textos em português e inglês |
| `EditorView.swift`, `Scrub.swift` | Janela de edição e os campos que mudam rolando |
| `RoutineStore.swift`, `Models.swift` | Dados, rotina do dia e avisos |

### Traduções

Os textos ficam em português no código e passam por `tr("…")`; o texto em português é a chave, e o [Localizable.xcstrings](notchd/Localizable.xcstrings) guarda a versão em inglês e em português de cada um. Ao criar um texto novo, ponha-o dentro de `tr()` e compile pelo Xcode: a chave nova aparece no catálogo, pronta para as duas traduções. O app escolhe português para Macs em português e inglês para o resto; para forçar um idioma, rode com `-appLanguage en` ou `-appLanguage pt-BR`.

O ícone do app é desenhado por um script: `swift tools/make-icon.swift saida.png` gera a imagem de 1024 px, e os tamanhos menores em `notchd/Assets.xcassets` saem dela.

Opções úteis para testar, rodando o executável em `notchd.app/Contents/MacOS/notchd`:

| Opção | O que faz |
|---|---|
| `--snapshot arquivo.png` | Desenha os estados da ilha e dos widgets numa imagem e sai |
| `--demo` | Modo de gravação: dados de exemplo e um fundo que cobre a tela. Espaço roda um passeio automático, as teclas 1 a 5 mudam o bichinho e Esc sai |
| `--demo-alert claude` | Passa o bichinho por todos os humores |
| `--demo-alert confetti` | Mostra o aviso de dia completo |
| `--dump-editor arquivo.png geral` | Salva a janela do editor; também aceita `galeria`, `tipo:agenda` ou `vaga:0` |
| `--update-check` | Consulta a última Release no GitHub e mostra no terminal se é mais nova que a instalada |
| `--claude-print` | Mostra no terminal o limite e a atividade lidos do Claude |

Com `--dump-editor`, a variável `NOTCH_EDITOR_HEIGHT=1000` deixa a janela mais alta, para caber tudo na imagem.

### Publicar uma versão

O aviso de versão nova olha as Releases do GitHub, não os commits. Para a galera ser avisada:

1. Suba o `MARKETING_VERSION` do projeto (por exemplo, de `1.0` para `1.1`) e faça o commit.
2. Crie a tag com o mesmo número e um `v` na frente, e envie: `git tag v1.1 && git push origin v1.1`.
3. No GitHub, publique uma Release a partir dessa tag, com as novidades no texto.

Rascunhos e pré-lançamentos não avisam ninguém.

## Aviso

Projeto pessoal, sem vínculo com a Apple, a Anthropic ou o Spotify. "Claude" é marca da Anthropic e "Spotify" é marca da Spotify AB. As logos aparecem só para indicar as integrações.

## Licença

[MIT](LICENSE)
