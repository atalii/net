{ lib, config, ... }:

let
  baumgartner = "100.64.0.1";
  proxy =
    host: port: auth:
    (
      if auth then
        ''
          forward_auth localhost:9091 {
            uri /api/authz/forward-auth
            copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
          }
        ''
      else
        ""
    )
    + ''
      reverse_proxy * "http://${host}:${toString port}"
      log
    '';

  proxyBaum = proxy baumgartner;
in
{
  imports = [
    ./hardware-configuration.nix
    ./networking.nix
  ];

  options = {
    # Override default logging on caddy for all hosts.
    services.caddy.virtualHosts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        logFormat = null;
      });
    };
  };

  config = {
    services.qemuGuest.enable = true;

    services.prometheus = {
      enable = false;
      exporters.node = {
        enable = true;
        enabledCollectors = [
          "logind"
          "systemd"
        ];
        listenAddress = "127.0.0.1";
      };
    };

    services.alloy.enable = true;
    environment.etc."alloy/config.alloy".text = ''
      loki.source.file "noumenal_experience_caddy_log" {
        targets = [
          {__path__ = "/var/log/caddy/default.log", "color" = "pink"},
        ]
        forward_to = [loki.write.baumgartner.receiver]
        tail_from_end = true
      }

      loki.write "baumgartner" {
        endpoint {
          url = "http://100.64.0.1:3100/loki/api/v1/push"
        }
      }
    '';

    systemd.services.caddy.environment."CADDY_ADMIN" = "100.108.104.117:2019";
    services.caddy = {
      enable = true;

      logFormat = ''
        output file /var/log/caddy/default.log {
          # We don't care much since this gets ingested into Loki.
          roll_size 10MiB
          roll_keep 2
          mode 0644
        }
        format json
      '';
      globalConfig = ''
        metrics {
          per_host
        }
      '';

      virtualHosts = {
        "normal.style.computer".extraConfig = proxyBaum 7530 false;
        "evil.style.computer".extraConfig = ''
          log
          respond "evil style computer!!!"
        '';
        "tali.network".extraConfig = proxyBaum 7530 false;
        "auth.tali.network".extraConfig = proxy "localhost" 9091 false;
        "cabinet.tali.network".extraConfig = ''
          log
          @auth_required {
            not path /api/files/by-uuid/public/*
          }

          forward_auth @auth_required localhost:9091 {
            uri /api/authz/forward-auth
            copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
          }

          handle_path /api/* {
            reverse_proxy * http://100.64.0.1:6446
          }

          handle {
            reverse_proxy * http://100.64.0.1:6445
          }
        '';
        "cal.tali.network".extraConfig = proxyBaum 8192 false;
        "code.tali.network".extraConfig = proxyBaum 4444 true;
        "fedi.tali.network".extraConfig = proxyBaum 2370 false;

        "files.tali.network".extraConfig = ''
          root * /public
          file_server browse
          log
        '';

        "grafana.tali.network".extraConfig = proxyBaum 4000 true;
        "jellyfin.tali.network".extraConfig = proxyBaum 8096 false;
        "kanboard.tali.network".extraConfig = proxyBaum 2025 false;
        "opodsync.tali.network".extraConfig = proxyBaum 2026 false;
        "rss.tali.network".extraConfig = proxyBaum 1819 false;
        "noumenal-experience.tali.network".extraConfig = ''
          log
          reverse_proxy * localhost:9100
        '';
        };
    };

    services.authelia.instances."tla" = {
      enable = true;
      settings = {
        default_2fa_method = "totp";

        # Not doing anything complex with rules yet. Should be two factor soon.
        access_control.default_policy = "one_factor";

        session.cookies = [
          {
            domain = "tali.network";
            authelia_url = "https://auth.tali.network";
          }
        ];

        # I don't believe Migadu wants me to send email. However,
        # I could self-host an SMTP server just to be used for
        # communication with myself, thereby avoiding most of
        # the complications?
        notifier.filesystem.filename = "/var/lib/authelia-tla/authelia-notifs";
        storage.local.path = "/var/lib/authelia-tla/db.sqlite";
        authentication_backend.file.path = "/var/lib/authelia-tla/users.yml";

        identity_providers.oidc = {
          clients = [
            {
              client_name = "Miniflux";
              client_id = "6011ce6b-c1b6-4aa2-b9df-cc120ef3eb18";
              client_secret = "$pbkdf2-sha512$310000$WzsbVfu31uiuSuW4gP5e8A$Ljtp82HMau8Pu4r6lE7S3wURRYkroNS0aglj9GCVWSrfvW25w7djbN2FzrUzMA.Gj3BdEW0RvyfzYcKh9rIFsg";
              token_endpoint_auth_method = "client_secret_post";
              redirect_uris = [ "https://rss.tali.network/oauth2/oidc/callback" ];

              scopes = [
                "openid"
                "profile"
                "email"
              ];
            }
            {
              client_name = "TaliChat Testing";
              client_id = "a03fb6d7-85c9-4beb-b980-7edca343b289";
              client_secret = "$argon2id$v=19$m=65536,t=3,p=4$oKz97EgP9jx/p3QoGtoiAA$Z3Yx1COi54owDz+6CyL1T/IRdY2jAMB8sk0PgoCSVf0";
              token_endpoint_auth_method = "client_secret_post";

              scopes = [
                "openid"
                "profile"
                "email"
              ];
              redirect_uris = [ "http://localhost:8080/oidc/callback/tali" ];
            }
          ];
        };
      };

      secrets.storageEncryptionKeyFile = "/var/lib/authelia-tla/storage-enc-key";
      secrets.jwtSecretFile = "/var/lib/authelia-tla/jwt-secret";

      secrets.oidcIssuerPrivateKeyFile = "/var/lib/authelia-tla/oidc_key";
      secrets.oidcHmacSecretFile = "/var/lib/authelia-tla/oidc_hmac_secret";
    };

    # We happen to have a whole lot of stuff to care about.
    backupVar = true;

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    boot.tmp.cleanOnBoot = true;
    zramSwap.enable = true;
    networking.hostName = "noumenal-experience";
    networking.domain = "";
    services.openssh.enable = true;
    users.users.root.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHlsdZRN8i12v5Uv2ZZtGqxqbf8T/n0H6U/UagIPUZy5 tali@thing-in-itself"
    ];
    system.stateVersion = "25.05";
  };
}
