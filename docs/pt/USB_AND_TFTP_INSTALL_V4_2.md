# Instalação Sem Abrir o Chassi (TFTP + USB) & Provisionamento USB (Projeto v4.2)

> **Languages / Idiomas:** [English](../USB_AND_TFTP_INSTALL_V4_2.md) | **Português** | [Español](../es/USB_AND_TFTP_INSTALL_V4_2.md)
>
> [Voltar ao README](../../README.md) | [Painel LuCI Nativo v4.2](PA200_LUCI_V4.md) | [Detalhes Técnicos](../TECHNICAL_DETAILS.md)

O **Projeto v4.2** adiciona suporte completo para **instalação sem abrir o chassi e provisionamento de firmware via USB** no Palo Alto Networks PA-200 — permitindo substituir o PAN-OS original (com backup completo opcional do SSD para o pendrive!) ou atualizar appliances OpenWrt existentes **sem nunca abrir a tampa**.

---

## Por que TFTP + USB? (Realidade do Hardware)
- O bootloader original do PanOS (`U-Boot 4.1.6.0-7`) **não** possui driver de armazenamento USB, portanto não consegue dar boot diretamente por pendrive.
- Porém, o U-Boot original **suporta** `tftpboot` pela porta Ethernet **MGMT (`octmgmt0`)** e `bootoctlinux` para carregar um kernel Linux ELF direto na RAM.
- Assim que nossa imagem leve **`openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` (~16 MiB)** sobe na RAM (~3 segundos via TFTP, bem abaixo do limite clássico de 32 MiB do TFTP), o kernel Linux ativa tanto o **armazenamento USB 2.0** quanto o **SSD SATA interno (`/dev/sda`)**, permitindo fazer backup do PAN-OS e instalar o OpenWrt de forma limpa a partir de um pendrive USB ou servidor HTTP!

---

## Cenário 1 — Instalação Limpa em um PA-200 com PAN-OS Original (Sem Abrir o Chassi)

### Passo 1: Preparar um Pendrive USB no seu PC
```bash
# Formata e popula o pendrive com /pa200-install/ e /pa200-update/ (+ SHA256SUMS),
# baixando automaticamente a última release do GitHub:
sudo ./scripts/prepare_pa200_usb.sh /dev/sdX --format

# Ou gravar direto em um pendrive FAT32/exFAT/ext4 já montado (sem precisar de sudo):
./scripts/prepare_pa200_usb.sh --dir /media/$USER/MYUSB
```

### Passo 2: Iniciar um Servidor TFTP no seu PC (IP `192.168.1.100`)
Coloque `openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` na raiz do servidor TFTP (por exemplo usando `dnsmasq`, `tftpd-hpa` ou `atftpd`):
```bash
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root=./release
```

### Passo 3: Dar Boot no Instalador TFTP pelo U-Boot (Serial `9600 8-N-1`)
Conecte um cabo de console serial (`9600 8-N-1`) e um cabo Ethernet do PC à porta **`MGMT`** do PA-200, plugue o pendrive preparado na porta USB frontal/traseira do PA-200, ligue o equipamento, interrompa o U-Boot e execute:
```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x20000000 openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf
bootoctlinux 0x20000000 numcores=2 mem=0
```

### Passo 4: Fazer Backup do PAN-OS Original e Instalar o OpenWrt em `/dev/sda`
Assim que o shell live do instalador iniciar (console serial ou `ssh root@192.168.1.1`):
```sh
# Recomendado: faz backup de todo o SSD PAN-OS original para /pa200-backup/ no USB antes de instalar:
pa200-install-from-usb --ram auto --backup-panos

# Ou instalar diretamente sem backup:
pa200-install-from-usb --ram auto --no-backup

# Ou instalar via HTTP direto do seu PC sem pendrive (ex.: `python3 -m http.server 8000` em ./release):
pa200-install-from-usb --url http://192.168.1.100:8000 --ram auto
```
Quando exibir `SUCCESS!`, execute `reboot` — seu PA-200 iniciará automaticamente no OpenWrt!

### Reverter para o PAN-OS Original Sem Abrir o Chassi
Suba o `pa200-tftp-installer.elf` via TFTP, plugue o pendrive contendo `/pa200-backup/panos-sda-*.img.gz` e execute:
```sh
pa200-install-from-usb --restore-panos /pa200-backup/panos-sda-YYYYMMDD-HHMMSS.img.gz
```

---

## Cenário 2 — Atualizações Offline e Zero-Touch via USB (PA-200 Já com OpenWrt v4.2+)

### Opção A — Interface Web Assistida (`Appliance PA-200 → Provisionamento USB`)
1. Prepare um pendrive com `sudo make usb-prep DEV=/dev/sdX` (popula `/pa200-update/` com `*-ext4-sysupgrade.tar.gz` + `SHA256SUMS`).
2. Plugue o pendrive no PA-200 em funcionamento e abra **`https://192.168.1.1`** → **Appliance PA-200 → Provisionamento USB**.
3. Clique em **Scan USB Drives**, **Verify SHA256** e escolha **Upgrade (Keep Config)**, **Clean Flash (Reset)** ou **Backup Config to USB**.

### Opção B — Auto-Flash Zero-Touch via USB (Sem PC, Sem Navegador, Sem Serial!)
1. Prepare o pendrive com o gatilho explícito `--auto-flash`:
   ```bash
   sudo make usb-prep DEV=/dev/sdX AUTO=1
   # (Ou adicione `--clean-reset` para zerar as configurações do OpenWrt durante o auto-flash)
   ```
2. Plugue o pendrive no PA-200 ligado. O daemon hotplug (`90-pa200-usb-provision`) exige **3 travas obrigatórias de segurança**:
   - UCI `pa200_usb.main.auto_flash == '1'`
   - Arquivo gatilho explícito `/pa200-update/AUTO_FLASH_YES` presente
   - Validação positiva do **`SHA256SUMS`** para o arquivo `sysupgrade` do PA-200
3. Retorno visual pelos LEDs CPLD do painel frontal:
   - **`STATUS` piscando em âmbar:** Validado e gravando (`AUTO_FLASH_YES` é renomeado automaticamente para `AUTO_FLASH_DONE_<timestamp>` antes do reboot para evitar loop de gravação).
   - **`ALARM` piscando em vermelho:** Divergência de checksum ou arquivo inválido (detalhes gravados em `/pa200-update/flash-error.log`).

---

## Compilando o Instalador TFTP Leve a partir do Código-Fonte
```bash
make build           # Build completo do OpenWrt
make tftp-installer  # Gera o openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf (~16 MiB)
make release         # Coleta todos os artefatos + SHA256SUMS em ./release/
```
