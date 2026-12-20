# Home Network

Parents' site (amber) runs all UniFi:

| Device       | Count | Role                                                 |
| ------------ | :---: | ---------------------------------------------------- |
| UniFi Express |  1   | Gateway/router. Built-in ad blocking, so no Pi-hole or AdGuard |
| UniFi Express |  2   | Wi-Fi access points, wired to the backbone           |
| UniFi U6 Lite |  1   | Wi-Fi access point, wired to the backbone            |

The site-to-site link to the homelab is UniFi SD-WAN (Site Magic), configured in the UniFi UI. No Tailscale or WireGuard.

The `amber` node plugs into the spare Ethernet port on one of the Expresses.
