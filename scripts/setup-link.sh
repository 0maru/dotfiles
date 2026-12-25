#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/preset.sh
source "$(dirname "$0")/preset.sh"

mkdir -p \
  "$XDG_CONFIG_HOME" \
  "$XDG_CONFIG_HOME/pnpm" \
  "$HOME/.local/bin" \
  "$HOME/.claude" \
  "$HOME/.codex"

# AI 操作用のグローバル Playwright 更新コマンド
ln -sfv "$SCRIPTS_DIR/update-playwright" "$HOME/.local/bin/update-playwright"

# リポジトリの config ディレクトリにあるファイルを XDG_CONFIG_HOME にシンボリックリンクを貼る
for config_path in "$REPO_DIR"/config/*; do
  config_name="$(basename "$config_path")"
  case "$config_name" in
    pnpm | homebrew) continue ;;
  esac
  ln -sfv "$config_path" "$XDG_CONFIG_HOME"
done

# Homebrew が作る trust.json などを残し、実ディレクトリには Brewfile だけ配置する。
homebrew_config_dir="$XDG_CONFIG_HOME/homebrew"
if [ -L "$homebrew_config_dir" ]; then
  # 旧構成のリンク先で Brewfile 自体を上書きしないよう、ディレクトリのリンクを更新する。
  ln -sfnv "$REPO_DIR/config/homebrew" "$homebrew_config_dir"
else
  mkdir -p "$homebrew_config_dir"
  ln -sfv "$REPO_DIR/config/homebrew/Brewfile" "$homebrew_config_dir/Brewfile"
fi

# ~/.gitconfig が残っている環境でも agent 用設定が後勝ちするようにする
git config --file "$HOME/.gitconfig" --replace-all \
  'includeIf.onbranch:agent/**.path' "$XDG_CONFIG_HOME/git/conf.d/agent.conf"

# pnpm 10 以前は rc、11 以降は config.yaml からストア設定を読む。
# ストアのパスは ${HOME} で書く。~ だと版によって展開されず、別の場所にストアができる。
ln -sfv "$REPO_DIR/config/pnpm/rc" "$XDG_CONFIG_HOME/pnpm/rc"
# config.yaml には個別設定も書き込まれるので、初回だけ初期値を配置する。
pnpm_config="$XDG_CONFIG_HOME/pnpm/config.yaml"
if [ ! -e "$pnpm_config" ] && [ ! -L "$pnpm_config" ]; then
  cp -nv "$REPO_DIR/config/pnpm/config.yaml" "$pnpm_config"
fi
# XDG_CONFIG_HOME を引き継がない GUI アプリから起動した pnpm は ~/Library/Preferences/pnpm を読む。
if [ "$(uname -s)" = Darwin ]; then
  pnpm_preferences="$HOME/Library/Preferences/pnpm"
  if [ -d "$pnpm_preferences" ] && [ ! -L "$pnpm_preferences" ]; then
    echo "ERROR: ディレクトリがすでに存在します: $pnpm_preferences" >&2
    exit 1
  fi
  ln -sfnv "$XDG_CONFIG_HOME/pnpm" "$pnpm_preferences"
fi

# シンボリックリンクを貼ったファイルからXDG_CONFIG_HOME 以外に配置しているファイルにもシンボリックリンクを貼る
ln -sfv "$XDG_CONFIG_HOME/zsh/.zshenv" "$HOME/.zshenv"

# Claude Code
ln -sfv "$XDG_CONFIG_HOME/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
ln -sfv "$XDG_CONFIG_HOME/claude/settings.json" "$HOME/.claude/settings.json"
ln -sfv "$XDG_CONFIG_HOME/claude/statusline.ts" "$HOME/.claude/statusline.ts"

claude_hooks_src="$XDG_CONFIG_HOME/claude/hooks"
claude_hooks_dest="$HOME/.claude/hooks"
if [ -d "$claude_hooks_dest" ] && [ ! -L "$claude_hooks_dest" ]; then
  # 既存ディレクトリではローカルの hook と共存できるよう個別にリンクする。
  for hook in "$claude_hooks_src"/*; do
    target="$claude_hooks_dest/${hook##*/}"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
      echo "ERROR: 同名の hook がすでに存在します: $target" >&2
      exit 1
    fi
    ln -sfnv "$hook" "$target"
  done
elif [ -L "$claude_hooks_dest" ] || [ ! -e "$claude_hooks_dest" ]; then
  ln -sfnv "$claude_hooks_src" "$claude_hooks_dest"
else
  echo "ERROR: ディレクトリではありません: $claude_hooks_dest" >&2
  exit 1
fi

# Codex
codex_config_src="$XDG_CONFIG_HOME/codex/config.toml"
codex_config_dest="$HOME/.codex/config.toml"

# config.toml は個別に編集できるよう、シンボリックリンクではなく実ファイルで配置する
python3 "$SCRIPTS_DIR/sync-codex-config.py" \
  --source "$codex_config_src" \
  --dest "$codex_config_dest"

ln -sfv "$XDG_CONFIG_HOME/codex/AGENTS.md" "$HOME/.codex/AGENTS.md"
ln -sfv "$XDG_CONFIG_HOME/codex/hooks.json" "$HOME/.codex/hooks.json"

# Codex rules はディレクトリ単位 symlink にする。
for codex_subdir in rules; do
  target="$HOME/.codex/$codex_subdir"
  if [ -d "$target" ] && [ ! -L "$target" ]; then
    extras=$(find "$target" -mindepth 1 -maxdepth 1 ! -type l 2>/dev/null || true)
    if [ -n "$extras" ]; then
      echo "ERROR: $target に dotfiles 外の実体が残っています:" >&2
      echo "$extras" >&2
      echo "  -> 必要なら config/codex/$codex_subdir/ に移し、不要なら削除してから再実行してください" >&2
      exit 1
    fi
    rm -rf "$target"
  fi
  ln -sfn "$XDG_CONFIG_HOME/codex/$codex_subdir" "$target"
done

# codex-plugin-cc（Claude Code の Codex プラグイン）専用の CODEX_HOME。
# プラグインの task スレッドを ~/.codex から分け、Codex デスクトップアプリのサイドメニューに出さない。
# 認証と設定は ~/.codex を共有する（auth.json は Codex がリンク先を更新するので、ログインは1つのまま）。
# Claude Code の PreToolUse hook（codex-plugin-home.mjs）が claude-plugin.env を companion に渡す。
codex_plugin_home="$HOME/.codex-cc"
mkdir -p "$codex_plugin_home"
for codex_shared in auth.json config.toml AGENTS.md hooks.json rules skills; do
  ln -sfn "$HOME/.codex/$codex_shared" "$codex_plugin_home/$codex_shared"
done
printf 'CODEX_HOME=%s\n' "$codex_plugin_home" >"$codex_plugin_home/claude-plugin.env"
