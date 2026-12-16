{
  writeShellApplication,
  coreutils,
  gawk,
  imagemagick,
  jq,
  mako,
}:
writeShellApplication {
  name = "skwd-theme-opacity";
  runtimeInputs = [
    coreutils
    gawk
    imagemagick
    jq
    mako
  ];
  text = builtins.readFile ./opacity.sh;
}
