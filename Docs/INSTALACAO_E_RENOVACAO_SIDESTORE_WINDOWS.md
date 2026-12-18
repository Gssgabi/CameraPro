# Guia Completo de Instalação Gratuita no iPhone (Windows + SideStore) e Renovação Automática (7 Dias)

O **Câmera Pro** é distribuído gratuitamente como arquivo `.ipa` pronto para instalação sem **jailbreak**, sem **App Store** e sem pagamento da conta anual da Apple (Apple Developer Program US\$ 99/ano), utilizando o **SideStore** (`https://docs.sidestore.io/`).

> **Sobre a validade de 7 dias:** contas gratuitas da Apple (Apple ID pessoal comum) assinam aplicativos instalados por sideload com validade de **7 dias**. Com o SideStore, o computador Windows é necessário **apenas na configuração inicial**; todas as renovações seguintes ocorrem **diretamente no iPhone**, inclusive de forma automática pelo aplicativo **Atalhos**.

---

## Parte 1 — Requisitos Prévios (Windows)

1. **iPhone** com **iOS 17.0 ou superior** (ex.: iPhone XS, XR, 11, **12 Pro**, 13, 14, 15, 16, 17).
2. **PC com Windows 10 ou Windows 11** + cabo USB Lightning/USB-C original ou certificado.
3. **iTunes (versão tradicional da Apple, NÃO a da Microsoft Store)** e **iCloud para Windows**:
   - Baixe o instalador oficial da Apple (64-bit) conforme orientado em [docs.sidestore.io](https://docs.sidestore.io/).
4. **AltServer para Windows** (usado uma única vez para enviar o SideStore ao iPhone) + arquivo `SideStore.ipa` (ou `JitterbugPair` conforme a versão atual do SideStore).

---

## Parte 2 — Configuração Inicial pelo Windows (Uma Única Vez)

1. Conecte o iPhone ao PC Windows via cabo USB e toque em **"Confiar neste Computador"** no iPhone.
2. Abra o **AltServer** no Windows (ícone na bandeja do sistema), segure a tecla **`Shift`**, clique no ícone do AltServer → **Install AltStore / Sideload `.ipa`** e selecione o **`SideStore.ipa`**, inserindo seu **Apple ID gratuito** (recomendado utilizar um Apple ID secundário apenas por conveniência, embora sua conta pessoal também funcione; o aplicativo **nunca** coleta ou expõe credenciais).
3. No iPhone, acesse **Ajustes → Geral → Gestão de VPN e Dispositivo**, toque no seu e-mail em **App de Desenvolvedor** e escolha **Confiar**.
4. Ative o **Modo Desenvolvedor** em **Ajustes → Privacidade e Segurança → Modo Desenvolvedor** e reinicie o iPhone quando solicitado.
5. Gere o arquivo de pareamento (`.mobiledevicepairing`) usando o `JitterbugPair` no Windows (com o iPhone desbloqueado no cabo) e transfira-o para o iPhone (via app Arquivos / iCloud / AirDrop / cabo) para importá-lo na primeira abertura do **SideStore**.
6. Instale o app **StosVPN** (ou **WireGuard** com o perfil oficial do SideStore disponível na App Store / docs.sidestore.io) no iPhone e **ative a VPN local** antes de abrir o SideStore.

---

## Parte 3 — Instalando o Câmera Pro pelo Próprio iPhone

Você pode instalar de duas maneiras gratuitas:

### Opção A — Pela Fonte Oficial do SideStore (1 Clique — Recomendado)
1. Com a VPN local (StosVPN/WireGuard) ligada no iPhone e conectado ao Wi-Fi, abra o **SideStore**.
2. Vá na aba **Sources (Fontes)** → toque em **`+`** e cole a URL da fonte do repositório:
   `https://raw.githubusercontent.com/Gssgabi/CameraPro/main/sidestore-source.json`
3. O **Câmera Pro** aparecerá no catálogo. Toque em **GET / FREE** para baixar e assinar automaticamente no próprio iPhone.

### Opção B — Download Direto do `.ipa` (Releases do GitHub)
1. No Safari do iPhone, acesse a página de Releases de [`Gssgabi/CameraPro`](https://github.com/Gssgabi/CameraPro/releases) e baixe **`CameraPro.ipa`**.
2. Abra o **SideStore** (com a VPN local ligada), vá em **My Apps**, toque no **`+`** no canto superior esquerdo e selecione o arquivo `CameraPro.ipa` salvo no app **Arquivos**.
3. Aguarde a assinatura local concluir. Pronto — o **Câmera Pro** estará instalado nativamente sem marcas-d'água, anúncios ou limites!

---

## Parte 4 — Renovação Automática em Segundo Plano e pelo App Atalhos (Sem PC)

A Apple expira assinaturas gratuitas em **7 dias**. Para nunca perder acesso ao aplicativo:

### 1. Atualização em 2º Plano do SideStore
- No iPhone: **Ajustes → Geral → Atualização em 2º Plano** → certifique-se de que está **Ativada** para o **SideStore**.
- Dentro do **SideStore → Settings**, ative as notificações de lembrete e o serviço de renovação automática em segundo plano quando suportado.

### 2. Automação Recomendada via App **Atalhos** (Apple Shortcuts — a cada 4 ou 5 dias)
1. Abra o aplicativo nativo **Atalhos (Shortcuts)** no iPhone.
2. Toque na aba **Automação** (embaixo) → toque em **`+`** (canto superior direito).
3. Escolha **Horário do Dia** → defina um horário confortável (ex.: `09:00`), frequência **Semanal** (marque ex.: **Segunda e Quinta-feira**, garantindo renovação a cada 3–4 dias antes dos 7 dias!), e selecione **Executar Imediatamente** (sem perguntar).
4. Adicione as seguintes ações ao atalho:
   - **Ação 1:** *(Se usar WireGuard)* **Conectar VPN** (ou abrir a URL `stosvpn://connect` / verificar se a VPN local está ativa).
   - **Ação 2:** **Refresh All Apps** (ação nativa exposta pelo **SideStore** no aplicativo Atalhos).
   - *(Opcional)* **Ação 3:** **Mostrar Notificação** ("Câmera Pro renovado por mais 7 dias").

> **Orientação importante:** A automação só funciona quando o iPhone está conectado ao **Wi-Fi** e com a VPN local ativa.

---

## Parte 5 — Procedimento Manual de Emergência (Caso a Automação Falhe ou Passe de 7 Dias)

1. **Antes de completar 7 dias (sem PC):**
   - Ligue o Wi-Fi e ative o **StosVPN / WireGuard** no iPhone.
   - Abra o **SideStore** → aba **My Apps** → toque no botão **`7 days`** (ou **Refresh All**) ao lado de **Câmera Pro**.
   - O contador voltará imediatamente para **`7 days`**.
2. **Se passaram mais de 7 dias e o app não abre mais ("Câmera Pro Não Está Mais Disponível"):**
   - **NÃO apague o aplicativo do iPhone** (isso apagaria projetos/LUTs locais).
   - Ligue a VPN local e tente **Refresh All** diretamente pelo SideStore primeiro; se o próprio SideStore também expirou após 7 dias sem renovação, basta reconectar o iPhone ao PC Windows por 1 minuto, abrir o **AltServer → Install SideStore** (usando o mesmo Apple ID), e depois renovar o Câmera Pro pelo SideStore preservando todos os seus arquivos e ajustes!
