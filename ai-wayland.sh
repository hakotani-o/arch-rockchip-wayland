#!/bin/bash
set -eE

mkdir -p ./mnt/usr/local/bin
cp ./firstboot-growroot.sh ./mnt/usr/local/bin
chmod +x ./mnt/usr/local/bin/firstboot-growroot.sh


# ① 【SDDM対応】setupadmin の自動ログインを設定
# SDDMは conf.d 形式で設定を流し込むのがArchの標準で、スマートです
#mkdir -p ./mnt/etc/sddm.conf.d
#cat << 'EOF_SDDM' > ./mnt/etc/sddm.conf.d/autologin.conf
#[Autologin]
#User=setupadmin
#Session=labwc.desktop
#EOF_SDDM

# LightDM
mkdir -p ./mnt/etc/lightdm/lightdm.conf.d/
cat << 'EOF_LIGHTDM' > ./mnt/etc/lightdm/lightdm.conf.d/99-custom.conf
[Seat:*]
autologin-guest=false
autologin-user=setupadmin
autologin-user-timeout=0
autologin-session=labwc
EOF_LIGHTDM

# ③ ウィザードスクリプトの配置
cat << 'EOF' > ./mnt/usr/local/bin/gui-wizard.sh
#!/bin/bash

# 【Wayland対応】Zenity用の環境変数
export GDK_BACKEND=wayland

# 🌟【もう一味！】もし環境変数が空なら、現在のユーザー(UID:1000)の値を自動セット
[ -z "$XDG_RUNTIME_DIR" ] && export XDG_RUNTIME_DIR=/run/user/1000
[ -z "$WAYLAND_DISPLAY" ] && export WAYLAND_DISPLAY=wayland-0
[ -z "$DBUS_SESSION_BUS_ADDRESS" ] && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

# 🌟 誤作動する安全チェック（if文）はすべて削除しました！

# ========================================================
# ここから本番の入力画面
# ========================================================
NEW_USER=$(zenity --entry --title="Initial Setup" --text=" User name :" --width=400)

# キャンセルボタンが押された、または空欄だった場合の安全弁
# (自動起動のタイミングズレで空文字になった場合も、再起動せずSDDMをリスタートしてやり直します)
if [ -z "$NEW_USER" ]; then
    echo "[INFO] User input was empty. Restarting SDDM..." >> /tmp/wizard.log
    sudo systemctl restart sddm
    exit 0
fi

# --- これ以降のパスワード設定やmkinitcpioの処理はそのまま ---
while true; do
    PASS1=$(zenity --password --title="Initial Setup" --text=" Password 1 :")
    PASS2=$(zenity --password --title="Initial Setup" --text=" Password 2 :")
    if [ "$PASS1" = "$PASS2" ] && [ ! -z "$PASS1" ]; then
        break
    fi
    zenity --error --text="Not mach Password try again"
done

sudo useradd -m -s /bin/bash "$NEW_USER"
sudo usermod -aG wheel,users,video,render,autologin "$NEW_USER"
echo "$NEW_USER:$PASS1" | sudo chpasswd


if [ -f "/etc/mkinitcpio.conf.org" ]; then
    sudo cp /etc/mkinitcpio.conf.org /etc/mkinitcpio.conf
    sudo rm -f /etc/mkinitcpio.conf.org
    (
        echo "# Running inittramfs ..."
        sudo mkinitcpio -P 2>&1
	sudo ldconfig
        echo "# Completed."
    ) | zenity --text-info --title=""Recreate initramfs --width=600 --height=400 --auto-scroll
fi

# ==========================================
# 1. タイムゾーンの選択・設定
# ==========================================
SELECTED_TZ=$(awk '/^[^#]/ {print $3}' /usr/share/zoneinfo/zone.tab | sort | \
zenity --list \
  --title="Setup Time zone" \
  --text=" Please select a time zone. :" \
  --column="Time zone" \
  --width=400 --height=450)

if [ -n "$SELECTED_TZ" ]; then
    # 起動中なので timedatectl がそのまま使えます
    sudo  ln -s /usr/share/zoneinfo/"$SELECTED_TZ" /etc/localtime
fi


# ==========================================
# 2. キーボードレイアウトの選択・設定
# ==========================================
# 主要なレイアウトのみを厳選してリスト化（ユーザーが迷わないため）
SELECTED_KEYMAP=$(zenity --list \
  --title=" Setup Keyboard" \
  --text=" Please select a keyboard layout. :" \
  --column="Code" --column="Keyboard layout" \
  --hide-column=1 \
  "jp" "Japanese layout (jp)" \
  "us" "US layout (us)" \
  "uk" "UK layout (uk)" \
  --width=500 --height=300)

if [ -n "$SELECTED_KEYMAP" ]; then
    # localectl コマンドで、コンソールとX11/Wayland両方のキーボードを同時に設定
    sudo localectl set-x11-keymap "$SELECTED_KEYMAP"
    echo "XKB_DEFAULT_LAYOUT=$SELECTED_KEYMAP" | sudo tee -a /etc/environment
    echo "XKB_DEFAULT_MODEL=pc105" | sudo tee -a /etc/environment
    sudo sed -i "s/XKB_DEFAULT_LAYOUT=jp/XKB_DEFAULT_LAYOUT=$SELECTED_KEYMAP/" /home/$NEW_USER/.config/labwc/environment 
fi


# ==========================================
# 3. システム言語（LANG）の選択・設定
# ==========================================
# ディスクイメージ内に事前に生成（locale-gen）されている主要言語を選択肢にする
SELECTED_LANG=$(zenity --list \
  --title="Setup Locale" \
  --text="System language (LANG) :" \
  --column="Locale" --column="language" \
  --hide-column=1 \
  "ja_JP.UTF-8" "Japanese (ja_JP.UTF-8)" \
  "en_US.UTF-8" "English (en_US.UTF-8)" \
  --width=500 --height=300)

if [ -n "$SELECTED_LANG" ]; then
    # システム全体のロケールを設定
    echo "LANG=$SELECTED_LANG" | sudo tee -a /etc/environment
    sudo sed -i "s/#$SELECTED_LANG/$SELECTED_LANG/" /etc/locale.gen
    sudo locale-gen
    sudo sed -i "s/C.UTF-8/$SELECTED_LANG/" /etc/locale.conf
    sudo localectl set-locale LANG="$SELECTED_LANG"
    sudo sed -i "s/LANG=ja_JP.UTF-8/LANG=$SELECTED_LANG/" /home/$NEW_USER/.config/labwc/environment 
fi

# ========================================================
# 5.  Autologin labwc/xfce
# ========================================================

# Target username (change as needed, or retrieve from another zenity prompt)
TARGET_USER="$NEW_USER"
CONF_DIR="/etc/lightdm/lightdm.conf.d"
CONF_FILE="${CONF_DIR}/99-custom.conf"


# 1. Select Autologin (Enable / Disable)
AUTOLOGIN=$(zenity --list \
    --title="Initial Setup (1/2) - Autologin" \
    --text="Do you want user '${TARGET_USER}' to log in automatically at startup?" \
    --radiolist \
    --column="Select" --column="Option" --column="Description" \
    TRUE  "ON"  "Enable autologin" \
    FALSE "OFF" "Disable autologin (require password)" \
    --width=480 --height=220)

# Exit if cancelled (ESC or close button)
#[ -z "$AUTOLOGIN" ] && exit 1

# 2. Select Desktop Session
# Note: Make sure the session names match the .desktop filenames in /usr/share/wayland-sessions/
if [ "$AUTOLOGIN" = "ON" ]; then
SESSION=$(zenity --list \
    --title="Initial Setup (2/2) - Desktop Session" \
    --text="Please select the Wayland session to use:" \
    --radiolist \
    --column="Select" --column="Session" --column="Description" \
    TRUE  "labwc"        "labwc (Lightweight Wayland compositor)" \
    FALSE "xfce-wayland" "Xfce (Wayland session)" \
    --width=480 --height=220)
fi
# Exit if cancelled
#[ -z "$SESSION" ] && exit 1

#if [ "$AUTOLOGIN" = "ON" ]; then
#sudo tee "$CONF_FILE" > /dev/null <<EOF
#[Seat:*]
#autologin-user=${TARGET_USER}
#autologin-user-timeout=0
#autologin-session=${SESSION}
#user-session=${SESSION}
#EOF
#fi
#if [ "$AUTOLOGIN" != "ON" ]; then
#sudo tee "$CONF_FILE" > /dev/null <<EOF
#[Seat:*]
#user-session=${SESSION}
#EOF
#fi

if [ "$AUTOLOGIN" = "ON" ]; then
{
	echo "[Seat:*]"
	echo "autologin-user=${TARGET_USER}"
	echo "autologin-user-timeout=0"
	echo "autologin-session=${SESSION}"
	echo "user-session=${SESSION}"
} | sudo tee "$CONF_FILE" > /dev/null
else
#{
#	echo "[Seat:*]"
#	echo "user-session=${SESSION}"
#} | sudo tee "$CONF_FILE" > /dev/null
	sudo rm "$CONF_FILE"
fi

#echo "Configuration completed (Autologin: ${AUTOLOGIN}, Session: ${SESSION})"

sudo sed -i "s/setupadmin/$NEW_USER" /etc/sddm.conf.d/autologin.conf
sudo cp /etc/sudoers.d/setupadmin /etc/sudoers.d/$NEW_USER
sudo rm -f /home/setupadmin/.config
# 次回起動時に setupadmin を完全消去する1回限りのサービスを有効化
sudo systemctl enable setup-cleanup.service

zenity --info --text="Configuration is complete. The system will restart.  " --width=300
sudo rm -f /etc/xdg/autostart/first-boot-wizard.desktop
sudo reboot
EOF

# 実行権限を付与
chmod +x ./mnt/usr/local/bin/gui-wizard.sh

# 6 setupadmin 削除
cat << 'EOF_SETUPADMIN' > ./mnt/etc/systemd/system/setup-cleanup.service
[Unit]
Description=First Boot Cleanup Service
After=systemd-user-sessions.service

[Service]
Type=oneshot
# setupadmin のプロセスを強制終了したあと、ユーザーとホームディレクトリ>を完全削除し、このサービス自体を無効化
ExecStart=/usr/bin/bash -c "pkill -u setupadmin; userdel -r setupadmin; systemctl disable setup-cleanup.service;rm /etc/sudoers.d/setupadmin"
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF_SETUPADMIN


# 3. systemd サービスファイルの作成
cat << EOF4 > ./mnt/etc/systemd/system/firstboot-growroot.service
[Unit]
Description=First Boot Root Partition Resizer
After=local-fs.target
Before=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/firstboot-growroot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF4

# 4. 【Chromium仕様確認】
# Arch LinuxのChromiumは、環境変数ファイルを /etc/chromium/default ではなく
# 「/etc/chromium-flags.conf」として1行ずつフラグを並べる仕様が一般的です
mkdir -p ./mnt/etc
cat << 'EOF_CHROME' > ./mnt/etc/chromium-flags.conf
# 現在のデコーダ設定（維持）
--enable-features=AcceleratedVideoDecoder,V4l2VideoDecoder
--disable-features=UseChromeOSDirectVideoDecoder

# JFLimさんのおすすめ設定を追加
--ozone-platform-hint=auto
--enable-gpu-rasterization
--enable-zero-copy
--ignore-gpu-blocklist
--show-component-extension-options
--no-default-browser-check
--disable-pings
--media-router=0
#アドレスバーに chrome://gpu と入力して開き、Video Decode の項目が Hardware accelerated（緑色）になっているか確認します。
#YouTubeで4K動画を再生し、右クリックメニューの「詳細統計情報（Stats for nerds）」で Dropped Frames の増え方を確認します
EOF_CHROME

# ③ SDDMに「Xfce (Wayland)」の選択肢を追加する
#JFLimさんが動かしていたものと同じ「Xfce (Wayland)」をSDDMのメニューに出現させるため、以下のデスクトップエントリーファイルを生成します。

# 【Xfce Wayland対応】SDDM用のセッションファイルを作成
mkdir -p ./mnt/usr/share/wayland-sessions
cat << 'EOF_XFCE_WAY' > ./mnt/usr/share/wayland-sessions/xfce-wayland.desktop
[Desktop Entry]
Version=1.0
Name=Xfce (Wayland)
Comment=Run Xfce with Labwc backend
Exec=startxfce4 --wayland
Type=Application
DesktopNames=XFCE
EOF_XFCE_WAY

