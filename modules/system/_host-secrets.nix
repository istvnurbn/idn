# A host's own secrets file, secrets/<host>.yaml, and whether it exists yet.
# You create it when you set the host up (secrets/README.md), so until then
# aspects declare none of the secrets it holds and the host still builds.
# The sops aspect makes it the default sopsFile.
# Not a module (leading underscore); import it:
#   hostSecrets = import ../system/_host-secrets.nix host;
host: let
  file = ../../secrets + "/${host.name}.yaml";
in {
  inherit file;
  exists = builtins.pathExists file;
}
