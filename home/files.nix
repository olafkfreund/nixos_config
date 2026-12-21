{ pkgs, ... }: {
  # Place Files Inside Home Directory
  home.file.".emoji".source = ./files/emoji;

  # Community overlays for Omarchy's papercraft/arcade icon sets (#3850);
  # drawn by omarchy-theme-set-icons. Bump rev + hash for new icons.
  xdg.configFile."omarchy/icons".source = pkgs.fetchFromGitHub {
    owner = "sabb4th";
    repo = "omarchy-icons";
    rev = "3aa2889b4e9b217eb5fcb9250a2f93f6bf4d3c2b";
    hash = "sha256-GhMCIGdbcT+rXfX5WI5PLlowAXCrrARzo7jra1FaMFk=";
  };
}
