# Stable Codespaces toolchain: avoid Dev Container Features that run apt-get
# against third-party repositories bundled in the upstream Python image.
FROM mcr.microsoft.com/devcontainers/python:1-3.12-bookworm

ARG TERRAFORM_VERSION=1.11.4

USER root

RUN set -eux; \
    # Remove any Yarn APT source with an unavailable/expired signing key. \
    if [ -d /etc/apt ]; then \
      find /etc/apt -type f \( -name '*.list' -o -name '*.sources' \) -print0 \
        | xargs -0r grep -l 'dl.yarnpkg.com' \
        | xargs -r rm -f; \
    fi; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl unzip; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    case "$(dpkg --print-architecture)" in \
      amd64) AWS_ARCH="x86_64"; TF_ARCH="amd64" ;; \
      arm64) AWS_ARCH="aarch64"; TF_ARCH="arm64" ;; \
      *) echo "Unsupported architecture: $(dpkg --print-architecture)" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip" -o /tmp/awscliv2.zip; \
    unzip -q /tmp/awscliv2.zip -d /tmp; \
    /tmp/aws/install --bin-dir /usr/local/bin --install-dir /usr/local/aws-cli; \
    rm -rf /tmp/aws /tmp/awscliv2.zip; \
    curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TF_ARCH}.zip" -o /tmp/terraform.zip; \
    unzip -q /tmp/terraform.zip -d /usr/local/bin; \
    rm -f /tmp/terraform.zip; \
    chmod 0755 /usr/local/bin/terraform; \
    aws --version; \
    terraform version; \
    python3 --version

USER vscode
