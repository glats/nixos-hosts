{
  pkgs,
  config,
  githubUser,
  lib,
  ...
}:

let
  identities = import ../../shared/git-identity.nix;
  workEnabled = config.home.workProfile.enable or false;
in
{
  programs.git = {
    enable = true;
    lfs.enable = true;

    ignores = [ "**/.DS_STORE" ];
    settings = {
      user = {
        name = "placeholder";
        email = "placeholder";
      };

      github = lib.optionalAttrs (githubUser != null) { user = githubUser; };
      init.defaultBranch = "main";
      core.editor = "nvim -u NONE";
      gpg.program = "${pkgs.gnupg}/bin/gpg";
    };

    signing = {
      key = identities.signingKeyFallback;
      signByDefault = true;
    };

    includes =
      if workEnabled then
        [
          { path = "~/.config/git/identity-work"; }
          { path = "~/.config/git/signing-work"; }
          {
            contents.credential =
              identities.mkCredentialFromFile pkgs.gh
                config.sops.secrets."github/work_account".path;
          }
          {
            condition = "gitdir:~/Projects/**";
            path = "~/.config/git/identity-personal";
          }
          {
            condition = "gitdir:~/Projects/**";
            contents.credential = identities.mkCredential pkgs.gh "glats";
          }
          {
            condition = "gitdir:~/.config/nix/**";
            path = "~/.config/git/identity-personal";
          }
          {
            condition = "gitdir:~/.config/nix/**";
            contents.credential = identities.mkCredential pkgs.gh "glats";
          }
        ]
        ++ lib.optional (githubUser == null) {
          path = config.sops.templates."git-work-user".path;
        }
        ++ [
          {
            condition = "gitdir:~/Projects/**";
            contents = {
              user.signingKey = identities.signingKeyFallback;
              commit.gpgsign = true;
            };
          }
          {
            condition = "gitdir:~/Projects/**";
            path = "~/.config/git/signing-personal";
          }
          {
            condition = "gitdir:~/.config/nix/**";
            contents = {
              user.signingKey = identities.signingKeyFallback;
              commit.gpgsign = true;
            };
          }
          {
            condition = "gitdir:~/.config/nix/**";
            path = "~/.config/git/signing-personal";
          }
        ]
      else
        [
          { path = "~/.config/git/identity-personal"; }
          { path = "~/.config/git/signing-personal"; }
          { contents.credential = identities.mkCredential pkgs.gh "glats"; }
        ];
  };

  sops.templates = lib.mkIf workEnabled {
    "git-work-user".content = ''
      [github]
          user = ${config.sops.placeholder."github/work_user"}
    '';
  };

  home.activation.writeGitIdentity = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    _write_identity() {
      _mode="$1"
      _name_file="$2"
      _email_file="$3"
      _out_file="$HOME/.config/git/identity-$_mode"

      # sops-nix installs secrets asynchronously (launchd agent); wait briefly
      # so the first activation does not silently skip writing the identity.
      for ((i = 0; i < 50; i++)); do
        { [ -f "$_name_file" ] && [ -f "$_email_file" ]; } && break
        sleep 0.2
      done

      if [ ! -f "$_name_file" ] || [ ! -f "$_email_file" ]; then
        return 0  # skip silently if sops secrets not available
      fi

      mkdir -p "$(dirname "$_out_file")"
      _name="$(cat "$_name_file")"
      _email="$(cat "$_email_file")"
      printf "[user]\n    name = %s\n    email = %s\n" "$_name" "$_email" > "$_out_file"
    }
    ${lib.optionalString workEnabled ''
      _write_identity "work" \
        "${config.sops.secrets."identities/work_name".path}" \
        "${config.sops.secrets."identities/work_email".path}"
    ''}
    _write_identity "personal" \
      "${config.sops.secrets."identities/personal_name".path}" \
      "${config.sops.secrets."identities/personal_email".path}"
    ${identities.mkSigningIdentity {
      gpgProgram = "${pkgs.gnupg}/bin/gpg";
      guardProgram = "${pkgs.coreutils}/bin/false";
      entries =
        lib.optional workEnabled {
          scope = "work";
          fingerprint = config.sops.secrets."github/work_gpg_fingerprint".path;
        }
        ++ [
          {
            scope = "personal";
            fingerprint = config.sops.secrets."github/personal_gpg_fingerprint".path;
          }
        ];
    }}
  '';
}
