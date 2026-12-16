# Painel LuCI Nativo PA-200, Tema Escuro e Balanceador de Carga (Projeto v4.0 / v4.1)

> **Languages / Idiomas:** [English](../PA200_LUCI_V4.md) | **Português** | [Español](../es/PA200_LUCI_V4.md)
>
> [Voltar ao README](../../README.md) | [Firewall Enterprise & NGFW v3.1](ENTERPRISE_FIREWALL_V3.md) | [Detalhes Técnicos](../TECHNICAL_DETAILS.md)

O **Projeto v4.0 / v4.1** introduz o **`luci-app-pa200`** (aplicação web LuCI nativa para OpenWrt 24.10 com backend `rpcd` em `ucode` + interfaces JS no cliente), o **`luci-theme-material-dark`** (variante escura do tema Material selecionável em **Sistema → Sistema → Idioma e Estilo → Design**), suporte multilíngue pré-instalado (**English, Português BR/PT, Español, 日本語, 简体中文**) e uma imagem `initramfs` live-boot compactada em XZ.

---

## Recursos do `luci-app-pa200`

Localizado no menu LuCI em **Appliance PA-200**, o módulo disponibiliza visões com atualização automática:

### 1. Painel Geral (`Appliance PA-200 → Painel Geral`)
- **Painel Frontal Interativo:** Representação visual em tempo real do chassi do PA-200 (LEDs CPLD `PWR`, `STAT`, `ALM`, `HA`, `TEMP`, `FAN`) e das 5 portas RJ-45 (`MGMT`, `LAN0/WAN`, `LAN1`, `LAN2`, `LAN3`) com velocidade de link em tempo real (`100M` / `1000M` / `DOWN`).
- **Sistema, CPU %, SMP e Memória ECC (EDAC):** Status dual-core `CN6320`, consumo percentual de CPU (por núcleo `C0`/`C1`), versão do kernel, uptime, load average, uso de RAM ECC e contadores de hardware `EDAC` (`CE` / `UE`).
- **Resumo Térmico e Dual-Fan:** Temperatura da CPU (`W83792G temp1`), temperaturas dos módulos DDR3 (`jc42`), RPM e modo do `FAN2` (PWM primário) e estado/RPM do `FAN1` (conector DC auxiliar).
- **Trilhas de Tensão W83792G:** Leitura em tempo real de `Vcore`, `DDR3 VDDQ`, `+3.0V`, `AVCC`, `+3.3V`, `+2.5V`, `+5.0V` e `+5.0V Standby`.
- **Matriz Unificada de Serviços Enterprise e NGFW/SOC:** Status ao vivo (`RUNNING` / `Standby`), autostart, ações em 1 clique (**Iniciar / Parar / Reiniciar**) e atalhos diretos para a tela de configuração de cada serviço.

### 2. Térmica e Ventoinhas (`Appliance PA-200 → Térmica e Ventoinhas`)
- Editor UCI nativo para `/etc/config/pa200_fan` integrado à telemetria de sensores a cada 5 segundos.
- Configure o perfil do **FAN2 (`Q10`)** (`auto`, `quiet`, `full`), PWM mínimo (`16–240`), intervalo de leitura, histerese, offset das DIMMs DDR3 e os 5 patamares da curva térmica (`temp_low` .. `temp_crit`).
- Configure o modo DC auxiliar do **FAN1 (`Q23`)** (`auto`, `always`, `off`) e a temperatura de ativação (`fan1_on_temp`).

### 3. NGFW e SOC ao Vivo (`Appliance PA-200 → NGFW e SOC ao Vivo`)
- **Netifyd L7 DPI:** Contagem de fluxos ativos, % de CPU, RSS de memória, cache de hints DNS, contadores de pacotes/bytes por interface (`br-lan`, `lan0`) e dispositivos L2 ativos a partir de `/var/run/netifyd/status.json`.
- **Snort 3 IDS / IPS:** Modo configurado (`ids`/`ips`), método DAQ (`afpacket`/`nfq`/`pcap`), `HOME_NET`, filas NFQ, botão Iniciar/Parar e alertas recentes.
- **CrowdSec Behavioral IPS:** Status não-bloqueante do LAPI e Firewall Bouncer, tabela de decisões ativas, bouncers e coleções do Hub (com comandos rápidos quando em standby).
- **addrwatch & Descoberta LAN:** Controle do daemon `addrwatch`, tabela ARP IPv4 e **`arp-scan`** ativo em 1 clique na `br-lan` ou `lan0` com identificação de fabricante MAC.
- **FRR & strongSwan:** Resumo de rotas `vtysh` e status de túneis IKEv2 via `swanctl --list-sas`.

### 4. Balanceador de Carga (`Appliance PA-200 → Balanceador de Carga`)
- **Balanceamento Multi-WAN (`mwan3`):** Status online de WAN1/WAN2, latência e perda de pacotes por IP monitorado, alternância em 1 clique entre **Balanceado (Ativo-Ativo)** e **Failover** com pesos configuráveis, além de assistente rápido para configurar uma **WAN Secundária (`wanb`)** em uma porta livre (`lan1`–`lan3` ou USB Ethernet) e reverter para a `br-lan`.
- **HAProxy 3.0 Balanceador L4/L7:** Configuração UCI nativa (`/etc/config/pa200_lb`) para Serviços Virtuais / pools de backend (`http` L7 ou `tcp` L4, `roundrobin`/`leastconn`/`source`/`uri`, health checks ativos, `X-Forwarded-For`, sticky cookie), validação automática com `haproxy -c` antes de aplicar `/etc/haproxy.cfg` e telemetria ao vivo via `/var/run/haproxy.sock` + `/stats`.

### 5. Provisionamento USB (`Appliance PA-200 → Provisionamento USB`)
- Leitura de pendrives removíveis (`/dev/sd[b-z]*`, com o SSD SATA interno `/dev/sda` protegido), validação SHA-256, **Upgrade (Manter Config)** / **Clean Flash (Reset)** / **Backup de Config para USB** em 1 clique, política `AUTO_FLASH_YES` (`/etc/config/pa200_usb`) e atalhos para instalação TFTP+USB sem abrir o chassi. Veja [USB_AND_TFTP_INSTALL_V4_2.md](USB_AND_TFTP_INSTALL_V4_2.md).

### 6. Painel Frontal e CPLD (`Appliance PA-200 → Painel Frontal e CPLD`)
- Controle ao vivo (ON/OFF e triggers Linux: `none`, `timer`, `heartbeat`, `default-on`, `netdev`, `phy0rx`, etc.) dos 11 LEDs do CPLD Lattice `LCMXO640C` em `/sys/class/leds/pa200:*`.
- Botão **Identificar Chassi (6s)** (pisca `pa200:amber:ha`) e **Restaurar LEDs de Saúde**.
- Leitura ao vivo dos registradores de hardware do CPLD (`/sys/kernel/pa200_cpld/regs`).

---

## Arquitetura e Código-Fonte

- **Caminho do pacote:** [`openwrt-pa200/files/package/pa200/luci-app-pa200/`](../../openwrt-pa200/files/package/pa200/luci-app-pa200/)
- **Backend RPC (`rpcd-mod-ucode`):** [`luci.pa200`](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/ucode/luci.pa200) expondo `getHardwareStatus`, `getServicesStatus`, `setServiceAction`, `setLed`, `identifyAppliance`, `getNgfwTelemetry`, `getLoadBalancerStatus`, `setMwanPolicy`, `configureWan2`, `applyHaproxyConfig` e `runArpScan` via `ubus`.
- **ACL e Menu:** [`luci-app-pa200.json` (ACL)](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/acl.d/luci-app-pa200.json) e [`luci-app-pa200.json` (Menu)](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/luci/menu.d/luci-app-pa200.json).
- **Views Frontend:** `overview.js`, `cooling.js`, `ngfw.js`, `lb.js`, `leds.js` e `pa200.css`.

---

## Testes e Verificação no Hardware Real

Você pode testar o backend RPC `ubus` diretamente por SSH no PA-200:
```sh
ubus -v list luci.pa200
ubus call luci.pa200 getHardwareStatus
ubus call luci.pa200 getServicesStatus
ubus call luci.pa200 getNgfwTelemetry
```
E acessar o painel completo em **`https://192.168.1.1`** → **Appliance PA-200**.
