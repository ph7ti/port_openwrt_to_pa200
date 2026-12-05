# Guia Passo a Passo de Uso (Português)

> **Idiomas:** [English](../en/GUIDE.md) | **Português** | [Español](../es/GUIA.md) | [Voltar ao README](../../README.md)

Este guia cobre todas as etapas para instalar o **OpenWrt 24.10** em um firewall **Palo Alto Networks PA-200** — desde a abertura do chassi metálico até o acesso à interface web LuCI.

---

## Antes de Começar

### O que você vai precisar
- Um firewall **Palo Alto Networks PA-200** (testado em placa `MERLIN` rev `1.0`, SoC `CN6320`, `U-Boot 4.1.6.0-7`).
- Um **SSD SATA 2,5" reserva** (16 GB ou maior — altamente recomendado para manter o SSD original do PAN-OS intacto como backup imediato!).
- Um **PC com Linux** (nativo ou VM com passthrough USB) e um **adaptador SATA-para-USB** (ou porta SATA livre).
- Uma **chave Phillips** (para abrir o gabinete e soltar o suporte do SSD).
- *(Recomendado)* Um **cabo console RJ-45 padrão Cisco + adaptador USB-Serial** para acompanhar o log de boot (`9600 8-N-1`, sem controle de fluxo).
- *(Opcional)* Um segundo módulo **DDR3 UDIMM de 4 GB** compatível (o PA-200 possui **2 slots DDR3 padrão desktop** e suporta **8 GB de RAM**!).

### Avisos de Segurança
- **Risco zero de brick no U-Boot:** este procedimento **nunca** grava na Flash NOR interna de 8 MiB do U-Boot.
- **Confira com atenção o `/dev/sdX`:** gravar no disco errado apagará todos os dados dele. Sempre valide com `lsblk` antes de rodar o script.
- **Sempre desligue e desconecte a fonte de energia** do PA-200 antes de abrir o chassi ou manusear o SSD e a memória RAM.

---

## Passo 1 — Abrir o Chassi do PA-200

1. Desconecte a fonte de alimentação e todos os cabos de rede e console do PA-200.
2. Remova os parafusos que prendem a tampa superior metálica (laterais/traseira) e deslize/levante a tampa.
3. Localize o **SSD SATA 2,5"** (normalmente um Virtium StorFly de 16 GB) preso no suporte interno, ligado pelo cabo de dados SATA vermelho e pelo cabo de alimentação de 4 pinos.
4. Desconecte cuidadosamente os cabos SATA de dados e energia e desparafuse o SSD do suporte.
5. *(Opcional — Upgrade de RAM)* Observe os **dois slots DDR3 azuis** próximos ao dissipador da CPU (`J9`/`J10`). Se você tiver um segundo pente DDR3 de 4 GB compatível (por exemplo, de outro PA-200 descartado), instale-o no slot livre agora para totalizar **8 GB de RAM**.

---

## Passo 2 — Fazer Backup do SSD Original (Altamente Recomendado)

Mesmo usando um segundo SSD reserva para o OpenWrt, é uma excelente prática guardar uma imagem completa do SSD original:

1. Conecte o SSD **original** no seu PC Linux via adaptador SATA-USB.
2. Identifique o dispositivo (substitua `/dev/sdX` pela letra correta):
   ```bash
   lsblk -o NAME,SIZE,MODEL,LABEL
   ```
3. Gere um backup completo compactado:
   ```bash
   sudo dd if=/dev/sdX bs=4M status=progress | gzip -1 > ~/pa200_original_panos.img.gz
   ```
4. Desconecte o SSD original com segurança e guarde-o em local protegido.

---

## Passo 3 — Obter ou Compilar as Imagens do OpenWrt

Clone este repositório no seu PC Linux:
```bash
git clone https://github.com/ph7ti/port_openwrt_to_pa200.git
cd port_openwrt_to_pa200
```

### Opção A — Usar os Binários Pré-compilados (Mais Rápido)
1. Acesse a aba [GitHub Releases](https://github.com/ph7ti/port_openwrt_to_pa200/releases).
2. Baixe os arquivos abaixo para a pasta `./release/`:
   - `openwrt-octeon-generic-paloalto_pa200-vmlinux.elf`
   - `openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz`
   - *(Opcional)* `openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin`
   - `SHA256SUMS`
3. Valide a integridade dos arquivos:
   ```bash
   (cd release && sha256sum -c --ignore-missing SHA256SUMS)
   ```

### Opção B — Compilar do Código-Fonte (para Customizar Pacotes ou Kernel)
Certifique-se de ter pelo menos **20 GB livres** em uma partição Linux (`ext4` — **não** compile em NTFS/FAT):
```bash
# Instalar dependências de compilação (Debian / Ubuntu 22.04 / 24.04)
sudo apt update && sudo apt install -y \
  build-essential flex bison g++ gawk gettext git libncurses-dev \
  libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget

# Compilar a imagem padrão do PA-200 (já inclui LuCI + ferramentas de diagnóstico)
make build

# OU abrir o menuconfig para escolher pacotes antes de compilar:
make menuconfig
```
Os binários compilados e o arquivo `SHA256SUMS` serão gerados automaticamente em `./release/`.

---

## Passo 4 — Gravar o SSD SATA de Destino

1. Conecte o **SSD SATA reserva** (destino do OpenWrt) no seu PC Linux.
2. Confirme com atenção o nome do dispositivo (por exemplo `/dev/sdb`):
   ```bash
   lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
   ```
3. Execute o script de gravação (substitua `/dev/sdb` pelo seu SSD de destino):
   ```bash
   sudo ./scripts/flash_pa200_ssd.sh /dev/sdb
   ```
4. Quando o script perguntar **quanta memória RAM há no seu PA-200**:
   - Aperte **`Enter`** (ou digite `1`) para **4 GB** *(padrão — PA-200 original de fábrica)*.
   - Digite **`2`** para **8 GB** *(se você fez upgrade com um segundo módulo DDR3 de 4 GB)*.
   - Digite **`3`** para **Autodetecção** *(usa toda a RAM reportada pelo U-Boot)*.
   - *(Você também pode informar diretamente via `--ram 4`, `--ram 8` ou `--ram auto`.)*
   O script ajusta automaticamente o parâmetro `mem=` embutido no `/boot/vmlinux.oct2-mp` gravado no SSD — assim **a mesma imagem pré-compilada funciona com segurança em equipamentos de 4 GB e 8 GB!**
5. Confira o resumo do disco exibido pelo script e digite **`YES-PA200`** para confirmar.

**O que o script cria no SSD:**
- **Partição 1 (`128 MiB`, `ext3` clássico sem *extents* do ext4):** armazena `/boot/vmlinux.oct2-mp` (exatamente o caminho que o U-Boot 4.1.6 carrega automaticamente em `ide 2:1`).
- **Partição 2 (todo o espaço restante, `ext4`):** sistema de arquivos raiz (`/`) completo e gravável do OpenWrt.

5. Quando aparecer `SUCCESS!`, desconecte o SSD com segurança do PC.

---

## Passo 5 — Montar Novamente e Ligar o PA-200

1. Parafuse o SSD gravado com OpenWrt no suporte interno do PA-200 e reconecte os cabos SATA de dados e energia.
2. Feche a tampa metálica e recoloque os parafusos.
3. *(Recomendado no primeiro boot)* Conecte o cabo console na porta RJ-45 **Console** e abra o terminal em **`9600` baud, `8-N-1`, sem controle de fluxo**:
   ```bash
   picocom -b 9600 /dev/ttyUSB0
   # ou: minicom -D /dev/ttyUSB0 -b 9600
   ```
4. Ligue o cabo de alimentação.
5. Acompanhe a inicialização:
   - O U-Boot exibirá `** Bad partition - ide 2:6 **` — **isso é normal e esperado!** É justamente o que aciona o fallback automático para a partição 1 (`ide 2:1`), carregando `/boot/vmlinux.oct2-mp` sozinho após a contagem de 5 segundos.
   - Aguarde cerca de 25–30 segundos para o OpenWrt 24.10 concluir o boot.
   - Aperte **`Enter`** na console serial para acessar o shell `root@OpenWrt:~#`.

---

## Passo 6 — Acessar pela Rede, LuCI e SSH

Mapeamento padrão das portas frontais no OpenWrt:

| Porta Física | Interface Linux | PHY / Velocidade | Papel Padrão |
| :--- | :--- | :--- | :--- |
| **MGMT** (RJ-45 isolada ao lado da USB) | `mgmt0` | Broadcom BCM5241 (10/100) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Porta 1** (mais à esquerda do bloco de 4) | `lan0` | Marvell 88E1240 (10/100/1000) | **WAN** (cliente DHCP) |
| **Porta 2** | `lan1` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Porta 3** | `lan2` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Porta 4** | `lan3` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |

1. Conecte um cabo de rede do seu PC em **`MGMT`**, **`lan1`**, **`lan2`** ou **`lan3`**. Seu PC receberá automaticamente um IP na faixa `192.168.1.0/24` via DHCP.
2. Abra **`http://192.168.1.1`** no navegador para acessar a interface web **LuCI** (usuário `root`, sem senha inicialmente — defina uma senha imediatamente!).
3. Ou acesse via SSH:
   ```bash
   ssh root@192.168.1.1
   ```
4. Defina a senha de `root` e valide o sistema:
   ```sh
   passwd
   cat /sys/devices/system/cpu/online  # Deve exibir: 0-1 (ambos os núcleos ativos)
   free -m                             # Confirma toda a RAM (4 GB ou 8 GB)
   df -h                               # Confirma o rootfs ext4 (~14,4 GB no SSD de 16 GB)
   ip a                                # Confirma mgmt0 + lan0..lan3 com os MACs de fábrica
   hwclock -r                          # Confirma o RTC X1226 (troque a pilha CR1220 se zerar)
   cat /sys/bus/i2c/devices/0-002c/fan2_input   # Rotação atual da ventoinha (~2720 RPM em repouso)
   ls /sys/class/leds/                 # Todos os 11 LEDs do painel frontal (CPLD)
   ```

---

## LEDs Frontais, Controle Duplo de Ventoinhas e Expansões (v2.0)

- **LEDs Automáticos do Painel Frontal:** `STATUS` acende **laranja/âmbar** durante o boot e muda para **verde fixo** quando o OpenWrt fica pronto; `FAN` e `TEMP` ficam **verdes** quando normais (mudando para vermelho/laranja e acionando `ALARM` vermelho em caso de falha da ventoinha ou superaquecimento). Todos os 11 LEDs (`/sys/class/leds/pa200:*`) também podem ser configurados no LuCI em **System → LED Configuration**.
- **Controle Automático de Duas Ventoinhas (`pa200-fancontrol`):**
  - **Ventoinha Principal (`FAN2`):** Monitora as temperaturas da CPU e das memórias DDR3 e ajusta a rotação suavemente entre **~2.720 RPM** (silencioso em repouso) e **4.115 RPM** (carga máxima), com histerese de 2 °C e *fail-safe* automático para 100%.
  - **2º Conector de Ventoinha (`FAN1`, próximo ao slot DDR3 `J10`):** Desbloqueado automaticamente via modo DC (`pwm1_mode = 0`, ~4.100–4.300 RPM). Permite escolher entre `auto` (liga ao atingir ≥ 55 °C), `always` (sempre ligada) ou `off`:
  ```sh
  uci set pa200_fan.main.mode='auto'        # FAN2 principal: auto | quiet | full
  uci set pa200_fan.main.fan1_mode='auto'   # FAN1 auxiliar: auto | always | off
  uci set pa200_fan.main.fan1_on_temp='55'  # Limiar (°C) da FAN1 no modo auto
  uci commit pa200_fan
  /etc/init.d/pa200-fancontrol restart
  ```
- **Wi-Fi Interno via Mini-PCIe (`358 RB` / `J5-1`, PCIe Port 0):** O slot Mini-PCIe interno (half-height) é ativo na Porta PCIe 0! A imagem v2.0 já traz drivers e firmwares para **Intel (`iwlwifi` + `iwl6000g2a` para Centrino 6205)**, **Atheros/Qualcomm (`ath9k`, `ath10k` + `qca988x`)** e **MediaTek (`mt76x2`)**, além de `wpad-basic-mbedtls` e `iw`. Conecte antenas externas **U.FL (MHF1) → RP-SMA** antes de ativar o rádio no LuCI em **Network → Wireless**. *(Obs.: a Intel 6205 suporta AP em 2.4 GHz e Cliente em 2.4/5 GHz; para AP Dual-Band 5 GHz completo, prefira placas Atheros/MediaTek. SSDs mSATA não são compatíveis pois o slot usa trilhas PCIe.)*
- **Suíte v3.1 — PA-200 Enterprise Firewall & NGFW/SOC ([Guia Completo](../ENTERPRISE_FIREWALL_V3.md)):** Acesse o LuCI via **HTTPS (`https://192.168.1.1`)** (com tema **Material** opcional), execute **`pa200-status`** no SSH/console para telemetria ao vivo de hardware/ECC/ventoinhas/NGFW e utilize **Snort 3** (IDS/IPS + `kmod-nft-queue`), **CrowdSec + Firewall Bouncer** (+ LuCI), **Netifyd** (DPI / App-ID L7), **addrwatch + arp-scan**, **Unbound** DNSSEC/DoT (+ LuCI), **PBR** (+ LuCI), **ACME** Let's Encrypt (+ LuCI), **HAProxy 3.0**, **Keepalived** HA VRRP (+ LuCI), **rsyslog** (SIEM), **softflowd** (NetFlow), **SNMPv3** (+ LuCI), **vnStat2** e **Watchcat** (+ LuCI), **banIP**, **Adblock + DoH**, **MWAN3**, **FRR** (BGP/OSPF), **WireGuard / OpenVPN / strongSwan IPsec (+ LuCI) / pronto para Tailscale**, **SQM/CAKE**, **nlbwmon**, **LuCI Statistics** (`lm-sensors`), containers **LXC** ([Tutorial LXC: Gentoo, Alpine, Debian & OpenWrt](../LXC_CONTAINERS.md)) e USB completo.

---

## Como Voltar ao PAN-OS Original

Como a Flash NOR do U-Boot **nunca foi alterada**:
1. Desligue o PA-200.
2. Recoloque o SSD Virtium original com PAN-OS (ou restaure `~/pa200_original_panos.img.gz` em um SSD de 16 GB com `gunzip -c ~/pa200_original_panos.img.gz | sudo dd of=/dev/sdX bs=4M status=progress`).
3. Ligue o equipamento — o PAN-OS voltará a iniciar normalmente.
