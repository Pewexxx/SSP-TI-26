# DNS Protector

Topologia testowa w Mininecie (Open vSwitch + Floodlight 1.2 + `dnsmasq`) do analizy i filtrowania ruchu DNS w sieci SDN.

## Topologia

![Topologia sieci](topology.svg)

## Pliki

- [projekt_topo.py](projekt_topo.py) — topologia Mininet, uruchomienie `dnsmasq` na `h3` oraz automatyczny start generatora ruchu na `h1`.
- [dns_generator.sh](dns_generator.sh) — cykliczny generator zapytań DNS (`wget`), czyszczący cache `dnsmasq` (`SIGHUP`), aby zapytania trafiały do serwerów upstream (`8.8.8.8`, `1.1.1.1`).
- [whitelist.txt](whitelist.txt) / [blacklist.txt](blacklist.txt) — listy domen (blokowanie jest obecnie wyłączone: `BLOCKING_ENABLED = False`).

## Uruchomienie

Wymagany jest działający kontroler Floodlight (domyślnie port `6653`).

```bash
sudo python projekt_topo.py <IP_KONTROLERA> [PORT]
```

Logi zapisywane są w `/tmp/dns-generator-h1.log` oraz `/tmp/dnsmasq-h3.log`.
