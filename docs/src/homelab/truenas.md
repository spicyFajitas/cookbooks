# TrueNAS

- [TrueNAS](#truenas)
  - [Netdata Configuration](#netdata-configuration)
  - [Certificate (Let's Encrypt via Cloudflare DNS)](#certificate-lets-encrypt-via-cloudflare-dns)

TrueNAS box uses ethernet port LAN 2

## Netdata Configuration

```bash
#------------------------------------------------------------------------------
# discord (discord.com) global notification options

# multiple recipients can be given like this:
#                  "CHANNEL1 CHANNEL2 ..."

# enable/disable sending discord notifications
SEND_DISCORD="YES"

# Create a webhook by following the official documentation -
# https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks
DISCORD_WEBHOOK_URL="<<paste in Discord webhook>>"

# if a role's recipients are not configured, a notification will be send to
# this discord channel (empty = do not send a notification for unconfigured
# roles):     
DEFAULT_RECIPIENT_DISCORD="netdata"
```

## Certificate (Let's Encrypt via Cloudflare DNS)

TrueNAS is LAN-only, so it uses the DNS-01 challenge. The `truenas.spicyfajitas.com` A record (unproxied, `10.100.10.15`) is managed by external-dns through `kubernetes/k3s-homelab/platform/cloudflared/truenas-dns.yaml`, and exists after merge.

1. Create a Cloudflare API token with `Zone:DNS:Edit` and `Zone:Zone:Read` on the `spicyfajitas.com` zone.
2. **Credentials > Certificates > ACME DNS-Authenticators > Add**
    - Authenticator: `cloudflare`
    - Name: `cloudflare`
    - API Token: the token from step 1
3. **Credentials > Certificates > Certificate Signing Requests > Add**
    - Name: `truenas`
    - Type: `Certificate Signing Request`
    - Key Type `RSA`, Key Length `2048`, Digest `SHA256`
    - Common Name and SAN: `truenas.spicyfajitas.com`
4. On the new CSR, click **Create ACME Certificate**
    - Identifier: `truenas-acme`
    - ACME Directory URI: `Let's Encrypt Production`
    - Terms of Service: checked
    - Domains: map `truenas.spicyfajitas.com` to the `cloudflare` authenticator
5. **System > General Settings > GUI > Settings**: set **GUI SSL Certificate** to `truenas-acme` and save. The web UI restarts.
6. Browse to `https://truenas.spicyfajitas.com`.

TrueNAS renews ACME certificates automatically. Update `href` and `ping` for TrueNAS in `kubernetes/k3s-homelab/apps/homepage/configmap.yaml` if you want homepage to use the hostname instead of the IP.
