Traduzido do README em inglês no commit `818a319`; em caso de divergência, prevalece a versão em inglês. [README em inglês](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link é um projeto independente, não oficial e de código aberto. A DJI (SZ DJI Technology Co., Ltd.) e suas afiliadas não desenvolvem, endossam ou patrocinam o projeto nem oferecem suporte a ele. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra e DJI Goggles N3 são marcas registradas de seu proprietário; são utilizadas aqui apenas para indicar os modelos compatíveis com o programa.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Ícone do Shramko Goggles Link: óculos com uma tela de PC no visor e um cabo USB" width="96" align="right">

**Espelhe a tela do seu PC no DJI Goggles 3 ou no DJI Goggles Integra pelo cabo USB — voe em qualquer simulador de FPV com seus óculos e use o rastreamento dos movimentos da cabeça (head tracking) no Goggles 3. Gratuito e de código aberto.** O launcher transmite a imagem do monitor aos óculos via USB em 1080p com até 100 fps, sem necessidade de entrada HDMI ou placa de captura.

Traduções da documentação para usuários: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md) · [简体中文](README.zh-Hans.md) · [Magyar](README.hu.md) · [Polski](README.pl.md).

**Fale conosco no [Discord](https://discord.gg/rRDyyAXRv5):** faça perguntas, compartilhe seus voos e conheça outros pilotos.

**Funciona no DJI Goggles 3 e no DJI Goggles Integra.** Muitos pilotos o usam no Goggles 3 (firmware 01.00.1300, 1400 e 1600); no Integra foi usado por nós e por Canaill51 (firmware 01.09.00.00). Gratuito e de código aberto.

No Goggles 3, o programa usa o modo de serviço do dispositivo para executar um pequeno receptor. Quando você fecha o aplicativo, os óculos voltam automaticamente para a tela da DJI. No Integra, ele usa a tela DJI Virtual Flight própria dos óculos e não instala nada neles. [Como funciona e o que saber →](../warnings.md)

<sub>Ao usar o programa, você aceita os termos de uso. Este software livre e de código aberto (AGPL-3.0) é fornecido no estado em que se encontra. Use-o por sua conta e risco. [Termos →](../warnings.md#terms-of-use)</sub>

**▶ Baixe o instalador pronto e veja tudo o que ele faz → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Veja uma demonstração de 35 segundos com o DJI Goggles 3 conectado a um PC: https://youtu.be/kaMC9F0RkKg**

[![Demo do Shramko Goggles Link: a área de trabalho do Windows dentro do DJI Goggles 3 via USB](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Status (v1.7.1; as notas estão em [docs/releases/1.7.1.md](../releases/1.7.1.md); 1.7.0: [docs/releases/1.7.0.md](../releases/1.7.0.md); 1.6.9: [docs/releases/1.6.9.md](../releases/1.6.9.md); 1.6.8: [docs/releases/1.6.8.md](../releases/1.6.8.md); 1.6.7: [docs/releases/1.6.7.md](../releases/1.6.7.md); 1.6.6: [docs/releases/1.6.6.md](../releases/1.6.6.md); 1.6.5: [docs/releases/1.6.5.md](../releases/1.6.5.md); 1.6.4: [docs/releases/1.6.4.md](../releases/1.6.4.md); 1.6.3: [docs/releases/1.6.3.md](../releases/1.6.3.md); 1.6.2: [docs/releases/1.6.2.md](../releases/1.6.2.md)):** funciona ao vivo nos **DJI Goggles 3** e nos **DJI Goggles Integra**. A última verificação completa ao vivo de um instalador construído nos Goggles 3 é a de 1.6.0 (uma unidade, firmware 01.00.1400, 2026-12-05: do zero após um ciclo de energia a janela ficou pronta em 3,8 s, do Start até a imagem levou 29 s, Stop 4,3 s; uma série em um ciclo de energia e duas sessões de 5 minutos terminaram com os óculos de volta ao seu próprio estado; detalhes em [docs/releases/1.6.0.md](../releases/1.6.0.md) e [docs/STATUS.md](../STATUS.md)); um candidato a 1.6.1 foi executado nos mesmos Goggles 3 e passou nas verificações da janela do programa. Integra: o instalador construído mostrou uma imagem a 54-77 fps no nosso próprio Integra, e Canaill51 executou o 1.6.5 lançado no dele (firmware 01.09.00.00), por isso ele é suportado e não é mais chamado de experimental. **Goggles 2** seguem **experimental**: a janela os inicia apenas pela tela dos Goggles depois que uma caixa de risco é marcada, e não os verificamos nós mesmos (veja [abaixo](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). O monitor do PC aparece dentro dos óculos via USB, 1080p, 50 ou 100 fps (99 enviados por segundo em um teste de 60 s com 1.4.0; 40-50 recebidos com um simulador na frente); nos Goggles 3 com rastreamento de cabeça, no Integra sem. Requer **Windows 10/11 64-bit**. Os Goggles 3 não precisam de **software da DJI**; Integra e Goggles 2 precisam do driver USB da DJI, que vem com o DJI Assistant 2. Gráficos AMD e Intel não foram verificados por nós. O download é um arquivo com sua versão no nome, `ShramkoGogglesLink-Setup-<version>.exe`.

> **🍎 macOS (versão não oficial):** espelhe a tela do seu Mac no DJI Goggles 3 usando o codificador de hardware da Apple, a ~100 fps / 1080p com head tracking. Um pacote beta, 1.6.5, está na [página de download](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/): o pacote foi testado com os óculos de jonkers71 em um Mac com chip Apple. Não houve testes em Macs com processador Intel. A configuração e o uso estão em **[mac/README.md](../../mac-app/README.md)**. Tem um Mac e quer ajudar? [#263](https://github.com/AndriiShramko/shramko-goggles-link/issues/263) leva dez minutos e não exige código; mais tarefas estão em [CONTRIBUTING](../../CONTRIBUTING.md). A versão para macOS foi testada em Apple Silicon (M1 Pro), macOS 15+, Goggles 3 firmware 01.00.1600.

> **🐧 Linux (experimental):** um launcher que você executa a partir do código-fonte, apenas para o DJI Goggles 3: X11 e Wayland com `--capture pipewire`. Nossa equipe ainda não testou essa versão com os óculos. Comece aqui: **[linux/README.md](../../core/README.md)**.

---

## Perguntas frequentes

- **Como uso meu DJI Goggles 3 como monitor de PC?** Conecte os óculos ao seu PC com o cabo USB e execute o Shramko Goggles Link. Ele transforma os óculos em uma tela USB e transmite sua tela do Windows para eles — sem HDMI, sem placa de captura.
- **Posso voar em um simulador de FPV no DJI Goggles 3?** Sim. Execute seu simulador (Liftoff, VelociDrone, nosso simulador gratuito [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV), por exemplo). Os óculos exibem tudo o que aparece na tela e enviam os dados de head tracking ao simulador.
- **Tela de PC no DJI Goggles 3 via USB com head tracking — isso é possível?** Sim, é exatamente o que esta ferramenta faz hoje: 1080p, ~100 fps, head tracking de 100 Hz encaminhado ao opentrack.
- **Preciso de uma placa de captura ou de uma porta HDMI nos óculos?** Não. O DJI Goggles 3 não tem entrada HDMI; o programa transmite vídeo em H.264 com codificação por hardware diretamente pelo cabo USB.
- **Posso usar o head tracking do DJI Goggles 3 em jogos ou simuladores de PC?** Sim — a orientação dos óculos (yaw/pitch/roll, 100 Hz) é enviada ao opentrack (UDP 4242), para que você possa olhar ao redor.
- **Do que preciso para executá-lo?** Windows 10/11 de 64 bits e o DJI Goggles 3 conectado por um cabo USB-C (para o Integra, veja [abaixo](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Nada mais: sem DJI Assistant 2, sem placa de vídeo específica. O programa configura o driver USB do Windows automaticamente na primeira execução. Basta confirmar a solicitação do Windows.
- **Funciona com o DJI Goggles Integra ou com o Goggles 2?** Integra: sim, há suporte desde a versão 1.6.1. Testamos o programa no nosso Integra (abra *More > DJI Virtual Flight* nos óculos primeiro; não há head tracking no Integra). Se a imagem não aparecer ao clicar em Start pela primeira vez, pressione Stop e Start novamente; a versão 1.6.1 deve reduzir a frequência desse problema, mas isso ainda não foi confirmado. Goggles 2: o suporte é experimental. Na interface, inicie pela tela Goggles após marcar a caixa de seleção para confirmar que você está ciente dos riscos. Nossa equipe ainda não testou esse modelo; veja [abaixo](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161). O N3 não é suportado. Os proprietários podem contribuir para a pesquisa com as ferramentas experimentais (desligadas por padrão).
- **Funciona em um Mac ou no Linux?** Apenas com o DJI Goggles 3. Mac: um pacote beta, [mac/README.md](../../mac-app/README.md). Linux: um launcher experimental a partir do código-fonte, [linux/README.md](../../core/README.md).
- **Por que meu PC não reconhece o DJI Goggles 3 via USB?** Em geral, os óculos estão em modo de suspensão, estão desligados ou foram ligados antes de o cabo ser conectado — veja [A janela exibe "Waiting for the goggles"](../../README.md#the-window-says-waiting-for-the-goggles) abaixo.

## Como o programa funciona

Os óculos DJI não têm entrada HDMI, então normalmente não é possível exibir neles a imagem do computador. O Shramko Goggles Link transforma os óculos em uma **tela USB para o seu PC**: o programa captura a imagem da tela, codifica o vídeo em H.264 na GPU NVIDIA (NVENC) e o envia pelo cabo USB para os óculos, onde um decodificador de hardware exibe a imagem nos visores. O resultado é bom o suficiente para voar em um simulador: 1080p a 50 ou 100 quadros por segundo, com o head tracking dos óculos enviado de volta ao PC. Consulte as medições de latência e a explicação de cada resultado em [docs/STATUS.md](../STATUS.md).

- **Um launcher, sem etapas manuais.** Ele detecta o modelo dos óculos via USB e adota automaticamente o procedimento adequado.
- **DJI Goggles 3 (testado em equipamento real):** um receptor é executado nos óculos com acesso root via depuração USB (ADB); um transmissor Windows (`eyepiece-pc`) envia vídeo H.264 codificado com NVENC pelo protocolo Eyepiece. O root e o processo injetado duram até os óculos serem desligados; ao ser encerrado, o programa restaura o modo enforcing do SELinux ou exibe as instruções de recuperação; os arquivos em `/vendor/natartos/` e `/data/local/tmp/` ficam até `--uninstall`. O programa nunca grava dados em `/system`.
- **DJI Goggles Integra (suportado desde 1.6.1) e Goggles 2 (experimental):** pela tela *DJI Virtual Flight* embutida nos óculos; sem head tracking. Testamos o instalador em um Integra real. Somente um colaborador testou o Goggles 2, com uma versão anterior do código.
- **Head tracking:** a orientação dos óculos (100 Hz) é encaminhada ao opentrack (UDP 4242) para que você possa olhar ao redor em um simulador.
- **Aplicativo complementar ao nosso simulador de FPV** — voe no [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) nos seus óculos.

## Requisitos

| Requisito | Necessário | Notas |
|---|---|---|
| Windows 10/11 de 64 bits | Sim | para o instalador. Mac: pacote beta, veja [mac/README.md](../../mac-app/README.md). Linux: experimental, a partir do código-fonte, veja [linux/README.md](../../core/README.md). Ambos apenas para o Goggles 3 |
| Placa de vídeo | Depende do modelo dos óculos | O programa tenta usar os codificadores nesta ordem: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), depois o processador (`libx264`, 60 fps). Em hardware real, testamos a codificação com GPU NVIDIA e também só com a CPU. Ainda não testamos GPUs AMD ou Intel. O Integra e o Goggles 2 funcionam apenas com NVIDIA ou AMD |
| DJI Assistant 2 | Não para o Goggles 3 | O Integra e o Goggles 2 exigem o driver USB incluído no DJI Assistant 2. O Goggles 3 funciona com o driver antigo (`libusb0_dji`), com o novo (`libusb0_device`, Assistant de ago/2023 em diante) ou sem nenhum deles. Nesse último caso, o Windows associa o driver WinUSB aos óculos na primeira execução. Se estiver aberto, o DJI Assistant 2 será fechado automaticamente, pois mantém acesso exclusivo à conexão USB dos óculos |
| **DJI Goggles 3** | **Verificado** | imagem, head tracking, vídeo 360 |
| DJI Goggles Integra | **Suportado** (1.6.1) | Testamos o instalador no nosso Integra; sem head tracking; abra *More > DJI Virtual Flight* nos óculos primeiro |
| DJI Goggles 2 | Experimental | Na interface, a transmissão só pode ser iniciada pela tela Goggles após marcar a caixa de seleção para confirmar que você está ciente dos riscos (ou `--experimental-bridge`); não testamos esse modelo com a versão publicada. Identificamos o firmware 01.13.00.00, sem confirmação de compatibilidade com outras versões |
| DJI Goggles N3 | Experimental (1.7.2+) | na janela, depois de aceitar o aviso; testadores da comunidade obtiveram imagem em alguns firmwares, não verificado por nós (não temos N3) |
| Android NDK r26+ | Apenas para compilar | apenas se você compilar o receptor para os óculos a partir do código-fonte (veja Quick start) |

## A janela exibe "Waiting for the goggles"

Essa mensagem indica que o Windows não detecta os óculos via USB. Nenhum programa no PC consegue resolver isso sozinho. Após 12 segundos, a janela mostra o diagnóstico e orienta você sobre o que fazer. Ela informa se detectou outro dispositivo DJI ou um dispositivo que o Windows não conseguiu identificar e se os óculos já funcionaram neste PC. Nos testes com o DJI Goggles 3, identificamos as seguintes causas, em ordem decrescente de frequência:

| O que aconteceu | O que o PC detecta | O que fazer |
|---|---|---|
| Os óculos estão em suspensão ou desligados. Quando não estão em uso, entram automaticamente em suspensão e, após 10 minutos nesse modo, desligam-se | Nada | Coloque os óculos. Se a tela continuar apagada, pressione e solte o botão liga/desliga. Em seguida, pressione-o novamente e mantenha-o pressionado por 2 segundos |
| Os óculos foram ligados **antes** de o cabo ser conectado. Nesse caso, a porta USB-C entra no modo de conexão com celular | Nada, mesmo com os óculos ligados e o cabo em boas condições | Mantenha o cabo conectado, desligue os óculos e ligue-os novamente |
| Os óculos estão desligados, mas carregando pelo PC | Os óculos aparecem na lista de dispositivos, mas não respondem | Ligue os óculos. O programa prosseguirá automaticamente |
| Cabo que só permite recarga, hub USB ou conector mal encaixado | Nada ou "Unknown USB Device" | Conecte o cabo USB-C fornecido com os óculos diretamente a uma porta USB do PC |

Não é preciso seguir uma ordem específica de inicialização. O programa aguarda a detecção dos óculos e prossegue automaticamente. Se você desconectar e reconectar o cabo ou reiniciar os óculos, a imagem também voltará automaticamente. Para visualizar as mensagens sem conectar nenhum equipamento, execute: `python scripts/simulate_waiting.py`.