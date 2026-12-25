FROM docker.cnb.cool/aosp/source/cnb-aosp-build

# 设置环境变量
ENV DEBIAN_FRONTEND=noninteractive \
    PUB_HOSTED_URL="https://mirrors.tencent.com/dart-pub" \
    FLUTTER_STORAGE_BASE_URL="https://mirrors.tencent.com/flutter" \
    SDK_TEST_BASE_URL="https://mirrors.tencent.com/AndroidSDK/"

# 合并所有系统包安装，减少层数
RUN apt-get update && apt-get install -y --no-install-recommends \
    net-tools sudo git supervisor \
    xfce4 xfce4-goodies xvfb dbus-x11 xterm novnc \
    wget libturbojpeg \
    fcitx5 fcitx5-chinese-addons ibus ibus-pinyin ttf-wqy-zenhei ttf-wqy-microhei \
    openjdk-11-jdk openjdk-17-jdk openjdk-21-jdk \
    websockify xdg-utils locales \
    && sed -i '/zh_CN.UTF-8 UTF-8/s/^# //g' /etc/locale.gen \
    && locale-gen \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# 安装 TurboVNC (支持客户端缩放)
RUN wget -q "https://github.com/TurboVNC/turbovnc/releases/download/3.1.3/turbovnc_3.1.3_amd64.deb" -O /tmp/turbovnc.deb \
    && dpkg -i /tmp/turbovnc.deb || apt-get install -f -y \
    && rm -rf /tmp/turbovnc.deb

# Android Studio download archives  | https://developer.android.google.cn/studio/archive
RUN axel -p -n 8 "https://edgedl.me.gvt1.com/android/studio/ide-zips/2026.1.1.8/android-studio-quail1-linux.tar.gz" -o /tmp/android-studio.tar.gz \
    && tar -xzf /tmp/android-studio.tar.gz -C /opt \
    && rm -rf /tmp/android-studio.tar.gz

# 平台版 Android Studio  | https://developer.android.google.cn/studio/platform?hl=zh-cn
RUN axel -p -n 8 "https://googledownloads.cn/android/asfp/asfp-Panda%202-2025.3.2.6-linux.deb" -o /tmp/asfp.deb \
    && dpkg -i /tmp/asfp.deb \
    && rm -rf /tmp/asfp.deb

# 安装 IDEA https://www.jetbrains.com.cn/idea/download/?section=linux
RUN axel -p -n 8 "https://download.jetbrains.com/idea/idea-2026.1.3.tar.gz" -o /tmp/idea.tar.gz \
    && tar -xzf /tmp/idea.tar.gz -C /opt \
    && rm -rf /tmp/idea.tar.gz \
    && mv /opt/idea-IU-* /opt/idea-IU

# 创建 vnc 用户并设置免密 sudo
RUN useradd -m -s /bin/bash vnc \
    && echo 'vnc ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/vnc \
    && chmod 0440 /etc/sudoers.d/vnc

# 复制 supervisord 配置文件
COPY supervisord.conf /etc/supervisor/conf.d/vnc.conf

RUN mkdir -p /home/vnc/Desktop /home/vnc/.config/autostart /home/vnc/.config/fcitx5 \
    && echo '[GroupLayouts]\n0=us\n\n[GroupList]\n0=Default\n\n[FirstProfile]\nFirstProfile=True\n\n[Profile]\nIMListOrder=True\n\n[Profile/IMList]\n0=fcitx-keyboard-us\n1=pinyin' > /home/vnc/.config/fcitx5/profile \
    && echo '[Desktop Entry]\nVersion=1.0\nType=Application\nName=IntelliJ IDEA\nIcon=/opt/idea-IU/bin/idea.png\nExec=/opt/idea-IU/bin/idea\nTerminal=false\nCategories=Development;IDE\nStartupNotify=true' > /usr/share/applications/IntelliJIDEA.desktop \
    && echo '[Desktop Entry]\nVersion=1.0\nType=Application\nName=Android Studio\nIcon=/opt/android-studio/bin/studio.png\nExec=/opt/android-studio/bin/studio\nTerminal=false\nCategories=Development;IDE\nStartupNotify=true' > /usr/share/applications/AndroidStudio.desktop \
    && echo '[Desktop Entry]\nVersion=1.0\nType=Link\nName=Applications\nIcon=folder\nURL=file:///usr/share/applications' > /home/vnc/Desktop/applications.desktop \
    && ln -sf /usr/share/applications/IntelliJIDEA.desktop /home/vnc/Desktop/IntelliJIDEA.desktop \
    && ln -sf /usr/share/applications/AndroidStudio.desktop /home/vnc/Desktop/AndroidStudio.desktop \
    && ln -sf /usr/share/applications/asfp.desktop /home/vnc/Desktop/asfp.desktop \
    && ln -sf /usr/share/applications/org.fcitx.Fcitx5.desktop /home/vnc/Desktop/Fcitx5.desktop \
    && cp /usr/share/applications/org.fcitx.Fcitx5.desktop /home/vnc/.config/autostart/ \
    && ln -sf /usr/share/novnc/vnc.html /usr/share/novnc/index.html \
    && chmod +x /home/vnc/Desktop/applications.desktop \
    # 全局环境变量注入
    && echo 'export GTK_IM_MODULE=fcitx\nexport QT_IM_MODULE=fcitx\nexport XMODIFIERS=@im=fcitx\nexport SDL_IM_MODULE=fcitx' > /etc/xprofile \
    && echo 'export GTK_IM_MODULE=fcitx\nexport QT_IM_MODULE=fcitx\nexport XMODIFIERS=@im=fcitx' > /home/vnc/.bashrc \
    && echo '\nexport GTK_IM_MODULE=fcitx\nexport QT_IM_MODULE=fcitx\nexport XMODIFIERS=@im=fcitx' >> /etc/profile \
    && echo '\nexport GTK_IM_MODULE=fcitx\nexport QT_IM_MODULE=fcitx\nexport XMODIFIERS=@im=fcitx' >> /etc/environment \
    # 强制让 vnc 用户拥有自己的全套家目录权限（必须放最后）
    && chown -R vnc:vnc /home/vnc

ENV LANG=zh_CN.UTF-8 \
    LANGUAGE=zh_CN:zh \
    LC_ALL=zh_CN.UTF-8

# 生成必要的 D-Bus UUID
RUN dbus-uuidgen --ensure=/etc/machine-id

# 构建镜像
# docker build -t docker.cnb.cool/${CNB_REPO_SLUG_LOWERCASE}:vnc -f vnc.Dockerfile . --push
