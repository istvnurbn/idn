# A tiny web server image for the Docker VM tests, built here so nothing is
# downloaded: busybox httpd on port 8080, serving "probe".
pkgs:
pkgs.dockerTools.buildImage {
  name = "probe";
  tag = "latest";
  copyToRoot = [pkgs.busybox (pkgs.writeTextDir "www/index.html" "probe")];
  config.Cmd = ["httpd" "-f" "-p" "8080" "-h" "/www"];
}
