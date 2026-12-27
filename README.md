# monitoring-ubuntu

A monitoring lab on Ubuntu virtual machines. One VM runs Prometheus, Alertmanager and Grafana. Two target VMs run node_exporter. Alerts are sent to Telegram.

## Requirements

1. An ARM64 host, for example a Mac with Apple Silicon (platform-agnostic later)
2. [Multipass](https://canonical.com/multipass)
3. Python 3
4. OpenSSL 3 or newer. The one included in macOS does not work
5. A Telegram bot token and a chat ID

## How to run

1. Install the Python dependencies:

   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r requirements.txt
   ```

2. Create `.env.tg` in the root of the repository. Put the bot token on the first line and the chat ID on the second:

   ```
   <bot_token>
   <chat_id>
   ```

3. Create the root CA, certificates and passwords. Press Enter at a prompt to generate a random password:

   ```bash
   ./scripts/gen-creds.sh
   ```

4. Render the cloud-init files into `build/`:

   ```bash
   ./render.py
   ```

5. Launch the VMs. Keep these names, because the certificates and the Prometheus targets depend on them:

   ```bash
   multipass launch 26.04 --name monitor --cloud-init build/monitor.yaml
   multipass launch 26.04 --name target-1 --cloud-init build/target.yaml
   multipass launch 26.04 --name target-2 --cloud-init build/target.yaml
   ```

6. Open the services:

   | Service | URL | Login |
   |---|---|---|
   | Prometheus | `https://monitor.local:9090` | `admin`, password in `certs/secrets/prometheus-admin` |
   | Alertmanager | `https://monitor.local:9093` | `admin`, password in `certs/secrets/alertmanager-admin` |
   | Grafana | `https://monitor.local:3000` | `admin`, password in `certs/secrets/grafana-admin` |

   The browser shows a certificate warning until you trust `certs/ca/ca.crt`.
