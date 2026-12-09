{
  pkgs,
  lib,
  ...
}:
{
  home.packages = with pkgs; [
    ripgrep
    fd
    tree-sitter
    nodejs
    python3
    git
    imagemagick
    lua5_1
    luarocks
    icu
  ];

  programs.neovim.enable = lib.mkForce false;

  home.file.".config/nvim/lua/plugins/nix/snacks.lua" = {
    text = ''
      return {
        "folke/snacks.nvim",
        opts = {
          image = {
            enabled = true,
            backend = "kitty",
          },
        },
      }
    '';
    force = true;
  };

  home.file.".config/nvim/lua/plugins/nix/image.lua" = {
    text = ''
      return {
        "3rd/image.nvim",
        build = "luarocks --lua-version 5.1 install magick",
        opts = {
          backend = "kitty",
          integrations = {
            markdown = {
              enabled = true,
              clear_in_insert_mode = false,
              download_remote_images = true,
              filetypes = { "markdown", "vimwiki" },
            },
          },
          max_width = 100,
          max_height = 12,
          max_height_window_percentage = math.huge,
          max_width_window_percentage = math.huge,
          window_overlap_level = 3,
        },
      }
    '';
    force = true;
  };

  home.file.".config/nvim/lua/plugins/nix-perf.lua" = {
    text = ''
      local warm_queries = {}

      local function load_if_installed(names)
        local ok_cfg, lazy_cfg = pcall(require, "lazy.core.config")
        if not ok_cfg or not lazy_cfg or not lazy_cfg.plugins then
          return
        end
        local present = {}
        for _, name in ipairs(names) do
          if lazy_cfg.plugins[name] ~= nil then
            present[#present + 1] = name
          end
        end
        if #present > 0 then
          pcall(require("lazy").load, { plugins = present })
        end
      end

      local function warm_ts_queries(lang)
        for _, kind in ipairs({ "highlights", "injections" }) do
          local ok, query = pcall(vim.treesitter.query.get, lang, kind)
          if ok and query ~= nil then
            warm_queries[lang .. ":" .. kind] = query
          end
        end
      end

      local function is_idle_normal()
        if vim.api.nvim_get_mode().mode ~= "n" then
          return false
        end
        local ok_snacks, snacks = pcall(require, "snacks")
        if ok_snacks and snacks.picker and snacks.picker.get then
          for _, picker in ipairs(snacks.picker.get()) do
            if picker.opts and picker.opts.source ~= "explorer" then
              return false
            end
          end
        end
        return true
      end

      local function defer_when_idle(delay_ms, fn, attempts)
        local remaining = attempts or 5
        vim.defer_fn(function()
          if is_idle_normal() then
            fn()
          elseif remaining > 0 then
            defer_when_idle(250, fn, remaining - 1)
          end
        end, delay_ms)
      end

      return {
        "folke/snacks.nvim",
        init = function()
          local uname = vim.uv.os_uname()
          if uname == nil or uname.sysname == "Darwin" then
            return
          end
          vim.g.snacks_animate = false
          local ok_lazy_cfg, lazy_cfg = pcall(require, "lazy.core.config")
          if ok_lazy_cfg and lazy_cfg.options and lazy_cfg.options.checker then
            lazy_cfg.options.checker.enabled = false
          end
          vim.api.nvim_create_autocmd("User", {
            pattern = "VeryLazy",
            once = true,
            callback = function()
              vim.schedule(function()
                load_if_installed({ "blink.cmp" })
                warm_ts_queries("vim")
              end)
              vim.defer_fn(function()
                load_if_installed({ "mini.icons", "render-markdown.nvim" })
                for _, mod in ipairs({
                  "snacks.picker",
                  "snacks.picker.core.picker",
                  "snacks.picker.core.finder",
                  "snacks.picker.core.list",
                  "snacks.picker.core.preview",
                  "snacks.picker.format",
                  "snacks.picker.preview",
                  "snacks.picker.source.files",
                }) do
                  pcall(require, mod)
                end
                warm_ts_queries("markdown")
                warm_ts_queries("markdown_inline")
              end, 30)
              defer_when_idle(120, function()
                load_if_installed({ "nvim-lspconfig" })
              end)
              defer_when_idle(220, function()
                load_if_installed({ "gitsigns.nvim", "copilot.lua" })
              end)
            end,
          })
        end,
      }
    '';
    force = true;
  };

  home.activation.ensureNvimConfig = lib.hm.dag.entryBefore [ "linkGeneration" ] ''
    if [ ! -d "$HOME/.config/nvim" ]; then
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/timeout 60s ${pkgs.git}/bin/git clone https://github.com/glats/nvim "$HOME/.config/nvim" \
        || echo "ensureNvimConfig: clone failed; skipping" >&2
    fi
  '';

  systemd.user.services.nvim-config-update = {
    Unit = {
      Description = "Update the Neovim configuration checkout";
      StartLimitIntervalSec = 900;
      StartLimitBurst = 5;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.writeShellScript "nvim-config-update" ''
        dir="$HOME/.config/nvim"
        ${pkgs.git}/bin/git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || exit 0
        ${pkgs.coreutils}/bin/timeout 60s ${pkgs.git}/bin/git -C "$dir" fetch --depth=1 origin || exit 1
        ${pkgs.git}/bin/git -C "$dir" merge --ff-only origin/main 2>/dev/null || true
      ''}";
      Restart = "on-failure";
      RestartSec = "30s";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
