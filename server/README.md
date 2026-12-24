# Co-op server

Lets players join each other with a code, so nobody forwards a port. It has two parts:

- **signaling** gives the host a code and passes a few connection messages between host and guest. The game itself does not go through it.
- **relay** is [coturn](https://github.com/coturn/coturn). It tells players their public address. When two routers refuse a direct connection, it carries the game between them.

## Deploy with Coolify

1. **DNS:** point `vagrant.tofighi.cloud` straight at the server. If you use Cloudflare, set the record to **DNS only**, because its proxy does not carry UDP.
2. **Firewall:** allow inbound **UDP 3478** and **UDP 49160–49259**. Do this in your provider's firewall, and in `ufw` if you use it.
3. **Create the app:** in Coolify, add a new resource from the GitHub repository. Set **Build Pack** to **Docker Compose**, **Base Directory** to `/server` and **Docker Compose Location** to `/docker-compose.yaml`.
4. **Secret:** add the environment variable `TURN_SECRET`. Use a long random value of letters and digits, such as the output of `openssl rand -hex 32`. Never commit it.
5. **Domain:** give the **signaling** service the domain `https://vagrant.tofighi.cloud:8080`. The `:8080` tells Coolify which container port to use. Players still connect on 443. Leave the **relay** service without a domain.
6. **Deploy**, then open <https://vagrant.tofighi.cloud/health>. It should say `ok`.

These settings expect a server whose public IP address is on its own network card, as on most VPSs. If yours sits behind NAT, add `--external-ip=<public address>` to the relay options.

To use another domain, set `TURN_HOST` in Coolify and change `network/co_op/signaling_url` in `godot/project.godot`. Then export the game again.

Deploy the server before you release a game that uses it. A new deployment closes every open code. Hosts in the lobby get a new one within a few seconds, and runs with a direct connection carry on.

## Test the relay

Open the [WebRTC trickle ICE page](https://webrtc.github.io/samples/src/content/peerconnection/trickle-ice/). Add `stun:vagrant.tofighi.cloud:3478` and select **Gather candidates**. A line of type `srflx` means UDP 3478 is open.

## Run it here

```powershell
cd server
npm ci
npm test
npm start
```

`python tools/check.py online` plays real sessions through a local copy.

## Limits

The relay allows 100 connections, 2 Mbit/s for each and 40 Mbit/s in total. Its credentials last four hours and are made for each guest who joins. The relay never reaches the server's private networks. A single address can open 20 connections and mistype 15 codes a minute. Change these in `docker-compose.yaml` and at the top of `signaling.mjs`.
