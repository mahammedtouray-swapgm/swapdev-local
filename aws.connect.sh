#!/usr/bin/env bash

USERNAME=mahammed

# ## Set up your AWS profile once
# aws configure sso
# SSO session name: swap
# SSO start URL: https://d-936785903a.awsapps.com/start
# SSO region: eu-west-1
# Pick account 730088662972 and role DevServer-Mahammed
# Default region: eu-west-1
# Profile name: swapdev

ssh_connect (){
    # first make sure key exists
    # Make your SSH key once
    if [[ ! -f ~/.ssh/swap-dev ]]; then
        ssh-keygen -t ed25519 -f ~/.ssh/swap-dev
    fi

    # Add ssh public to aws instance connect
    aws ec2-instance-connect send-ssh-public-key \
    --profile swapdev --instance-id i-09425b0451aa78ea6 \
    --instance-os-user ${USERNAME} --ssh-public-key file://~/.ssh/swap-dev.pub
}

sso_login (){
    # Every day sign in (lasts 4 hours)
    aws sso login --profile swapdev
}


connect_2_server (){
    # Open the dev server
    aws ec2-instance-connect ssh \
    --profile swapdev --instance-id i-09425b0451aa78ea6 \
    --os-user ${USERNAME} --connection-type eice --private-key-file ~/.ssh/swap-dev
}

connect_db_tunnel (){
    # DB SSH Tunnel
    ssh -i ~/.ssh/swap-dev -vN -L 5434:localhost:5434 -o \
    "ProxyCommand=aws ec2-instance-connect open-tunnel --profile swapdev --instance-id i-09425b0451aa78ea6" \
    ${USERNAME}@i-09425b0451aa78ea6
}

usage () {
    cat <<'EOF'
Usage: aws.connect.sh [option]
  --ssh-connect, -sc            Publish the SSH public key
  --sso-login, -sl              Sign in to AWS SSO
  --connect-2-server, -c2s      Connect to the dev server
  --connect-db-tunnel, -cdt     Open the database SSH tunnel
  -h, --help                    Show this help
EOF
}

# When executed as a script, map flags to the existing functions.
# When sourced, the functions remain available without running one automatically.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    case "${1:-}" in
        --ssh-gen|-sg)
            ssh_gen
            ;;
        --ssh-connect|-sc)
            ssh_connect
            ;;
        --sso-login|-sl)
            sso_login
            ;;
        --connect-2-server|-c2s)
            connect_2_server
            ;;
        --connect-db-tunnel|-cdt)
            connect_db_tunnel
            ;;
        -h|--help)
            usage
            ;;
        "")
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
fi


