# Câmera Pro (iOS)

Aplicativo nativo de **câmera profissional, gravação Log universal, ciência de cor 16/32-bit Float em Metal, biblioteca integral com 1.124+ LUTs/presets, 533+ efeitos cinematográficos e shaders ópticos, Auto Mode Universal, Auto Stabilize e Editor Não Destrutivo de Fotos e Vídeos** para iPhone (iOS 17.0+).

> **100% Gratuito, Offline e Livre (`GPL-3.0-or-later`):** sem anúncios, sem assinaturas comerciais, sem marcas-d'água e sem dependência obrigatória de APIs pagas.

---

## Principais Capacidades

- **Câmera Profissional Completa:** ISO manual/automático, Shutter Speed, Shutter Angle (`11,25°–360°`), **AutoMotion**, Foco manual/contínuo, **Rack Focus programável**, bloqueios AF/AE/AWB, Kelvin/Tint, seleção individual de lentes, macro, zoom programável, RAW/ProRAW DNG, HEVC 10-bit, Apple ProRes (hardware suportado), bitrate/resolução/FPS (`23,976–240`), Off-Speed, SMPTE Timecode, **Open Gate 4:3**, fotos durante gravação, SSD USB-C externo, **Pré-REC circular de 6s+**, e rastros de luz.
- **Balanço de Branco Profissional (Rabbit Cam):** medição ao vivo em Kelvin e Tint, conta-gotas de neutralização, cartão branco e cartão cinza 18%, calibração do nível de preto, preservação entre lentes, Color Match 3×3 entre câmeras e presets de iluminação.
- **Sistema Log Universal & Alta Precisão (16/32-bit Float):** Apple Log, Apple Log 2, **`CPLog10`** (otimizado no **iPhone 12 Pro** via captura HDR HLG BT.2020 de 10 bits), `CPLog8`, `CPFlat`, Panasonic V-Log/V-Gamut, Sony S-Log/2/3, Canon C-Log/2/3, Blackmagic Film Gen 5, DJI D-Log/M, ARRI LogC3/4, Rec.709, Rec.2020, Display P3, HLG, PQ e ACES (`ACEScct` / `ACEScg`).
- **1.124 LUTs & Presets Embarcados + Importação Universal:** todos os looks autorizados do **Chromasmith** (137), **EmulsionPresets** (451 `.xmp` com preservação separada de grão/claridade/dehaze), **G'MIC Film-Luts** (296), **OpenSourceLuts 16-bit** (154), **YOYO-Camera** (43), **Film-Camera-IOS** (8), **slaycamera** (5), **Harbeth** (2) e **28 LUTs técnicas 33³**, além de importador/exportador `.cube` 1D/3D, HaldCLUT PNG/TIFF 16-bit, `.xmp`, `.lrtemplate` e `.dng` com intensidade **0% a 200%**.
- **533 Efeitos Cinematográficos, Offcut & Shaders Metal:** Halação física com 7 controles, Bloom, Glow, Deep Glow, Film Grain orgânico, Black Mist, Difusão, Light Leaks, Film Burn, Gate Weave, Flicker, Poeira, Riscos, Lens Flare, todos os 21 efeitos **Offcut** (`Warp`, `Liquid Rays`, `Liquid Glass`, `Frosted Glass`, `Fluted Glass`, `Halftone CMYK`, `Slice Shift`, `Prismatic`, `God Rays`, `Ripples`, `Anamorphic`, etc.), **Paper Shaders Swift**, **ShadersKit**, **Harbeth** e **BBMetalImage**.
- **Auto Mode Universal (Botão Único):** avaliação diagnóstica por cena sem presets fixos, criando máscaras seletivas automáticas quando necessário e preservando efeitos estilísticos (como Halação) desligados quando a cena não precisa.
- **Auto Stabilize, Restauração & Remoção de Objetos:** Giroscópio CoreMotion + Fluxo Óptico Vision, Horizon Lock, Rolling Shutter, menor recorte dinâmico, Auto Deflicker, Auto Deblur, Denoise Espacial/Temporal, **AMD FSR 1.0 Metal**, RIFE BackwardWarp, HDR Merge, Focus Stacking e Inpainting não destrutivo.
- **Áudio Profissional 32-bit Float & IA Offline:** denoiser neural **`xiph/rnnoise`** nativo em C, EQ paramétrico + HPF, Compressor, Limiter, pista de segurança `-12 dB`, WAV 16/24 bits até 96 kHz, Teleprompter sincronizado com a voz (`SFSpeechRecognizer`), legendas SRT e Best-Take AI.
- **Editor Studio (`VideoEditorKit` + Liquid Glass) & Intercâmbio:** timeline multipista, cortes/divisão, velocidade, transições, keyframes, máscaras inteligentes Vision, Undo/Redo, proxies, Lote, Auto-Edit revisável e exportação **FCPXML v1.10 (DaVinci Resolve / Premiere Pro)** e **OpenTimelineIO (`.otio`)**.
- **Transmissão ao Vivo & Controle Remoto:** RTMP/RTMPS & SRT com LUTs/efeitos ativos, controle remoto Wi-Fi via navegador Windows/Mac (`http://<IP-do-iPhone>:8080`) e **SunCalc**.

---

## Instalação Gratuita no iPhone (Windows + SideStore — Sem Jailbreak)

Consulte o guia passo a passo completo em:
- **[`Docs/INSTALACAO_E_RENOVACAO_SIDESTORE_WINDOWS.md`](Docs/INSTALACAO_E_RENOVACAO_SIDESTORE_WINDOWS.md)**
- Fonte direta SideStore: `https://raw.githubusercontent.com/Gssgabi/CameraPro/main/sidestore-source.json`
- Download direto do `.ipa`: **[GitHub Releases (`CameraPro.ipa`)](https://github.com/Gssgabi/CameraPro/releases)**

---

## Documentação e Relatórios Obrigatórios

- **[Inventário Integral de Repositórios, Licenças, LUTs e Shaders](Docs/INVENTARIO_REPOSITORIOS_E_RECURSOS.md)**
- **[Relatório de Funcionalidades](Docs/RELATORIO_FUNCIONALIDADES.md)**
- **[Relatório de Compatibilidade (inclui iPhone 12 Pro)](Docs/RELATORIO_COMPATIBILIDADE.md)**
- **[Relatório de Desempenho e Memória](Docs/RELATORIO_DESEMPENHO.md)**
- **[Relatório de Testes Automatizados e Build](Docs/RELATORIO_TESTES.md)**
- **[Licenças](LICENSES.md)** e **[Créditos](CREDITS.md)**
