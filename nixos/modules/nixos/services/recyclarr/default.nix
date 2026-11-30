{ lib
, config
, pkgs
, ...
}:
with lib;
let
  cfg = config.mySystem.${category}.${app};
  app = "recyclarr";
  category = "services";
  description = "TRaSH guides sync";
  image = "ghcr.io/recyclarr/recyclarr:9.0.0@sha256:3e28a457efb96e4d6ca6ad51467535cc5108626a6146fcdda26d20ce4f6c06fd";
  user = "kah"; #string
  group = "kah"; #string
  port = 8000; #int
  appFolder = "/mnt/data/appdata/${app}";
  persistentFolder = "${config.mySystem.persistentFolder}/var/lib/${appFolder}";
  host = "${app}" + (if cfg.dev then "-dev" else "");
  url = "${host}.${config.networking.domain}";

  # Plain YAML, not pkgs.formats.yaml: the api_key fields use recyclarr's `!env_var` tag,
  # which the Nix generator can't emit. The keys come from the sops env file, so nothing
  # here is secret.
  recyclarrYaml = ./config.yml;
in
{
  options.mySystem.${category}.${app} =
    {
      enable = mkEnableOption "${app}";
      addToHomepage = mkEnableOption "Add ${app} to homepage" // { default = true; };
      monitor = mkOption
        {
          type = lib.types.bool;
          description = "Enable gatus monitoring";
          default = true;
        };
      prometheus = mkOption
        {
          type = lib.types.bool;
          description = "Enable prometheus scraping";
          default = true;
        };
      addToDNS = mkOption
        {
          type = lib.types.bool;
          description = "Add to DNS list";
          default = true;
        };
      dev = mkOption
        {
          type = lib.types.bool;
          description = "Development instance";
          default = false;
        };
      backup = mkOption
        {
          type = lib.types.bool;
          description = "Enable backups";
          default = true;
        };



    };

  config = mkIf cfg.enable {

    ## Secrets
    ## Read by podman --env-file, which keeps quotes literally, so this MUST be
    ## VAR=derp
    ## not VAR="derp"
    sops.secrets."${category}/${app}/env" = {
      sopsFile = ./secrets.sops.yaml;
      owner = user;
      inherit group;
      restartUnits = [ "${app}.service" ];
    };

    environment.persistence."${config.mySystem.persistentFolder}" = lib.mkIf config.mySystem.system.impermanence.enable {
      directories = [{ directory = appFolder; inherit user group; mode = "755"; }];
    };


    systemd.services."recyclarr" =

      {
        # The 9.x image runs a long-lived server and refuses CLI arguments. Calling the CLI
        # directly with no server address makes it start a temporary server for this one
        # sync, which needs no API key. The image sets the address, hence the unsetenv.
        # /config holds recyclarr's state; the store config is mounted over recyclarr.yml.
        script = ''
          ${pkgs.podman}/bin/podman run --rm \
          --user 568:568 \
          --unsetenv RECYCLARR_SERVER_URL \
          --entrypoint recyclarr \
          --env-file ${config.sops.secrets."${category}/${app}/env".path} \
          -v ${appFolder}:/config:rw \
          -v ${recyclarrYaml}:/config/recyclarr.yml:ro \
          ${image} \
          sync \
          --log debug
        '';
        path = [ pkgs.podman ];
        requires = [ "sonarr.service" "radarr.service" ];
        after = [ "sonarr.service" "radarr.service" ];
        startAt = "daily";

      };

  };
}
