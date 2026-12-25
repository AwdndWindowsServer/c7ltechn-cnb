FROM ubuntu:24.04

# https://cnb.cool/examples/mirrors/mirrors.cloud.tencent.com/-/tree/main/ubuntu
RUN sed -Ei "s@(security|ports|archive).ubuntu.com@mirrors.cloud.tencent.com@g" /etc/apt/sources.list.d/ubuntu.sources && \
    apt-get update && \
    apt-get install -y git \
    git-core \
    git-lfs \
    gnupg \
    flex \
    bison \
    gperf \
    build-essential \
    zip \
    curl \
    zlib1g-dev \
    gcc-multilib \
    g++-multilib \
    x11proto-core-dev \
    libx11-dev \
    libgl1-mesa-dev \
    libxml2-utils \
    libc6-dev \
    libc6 \
    libssl-dev \
    xsltproc \
    unzip \
    python3 \
    openjdk-8-jdk \
    rsync \
    ccache \
    htop \
    nload \
    mc \
    axel \
    zsh \
    openssh-server && \
    ln -s /lib/x86_64-linux-gnu/libncurses.so.6 /usr/lib/libncurses.so.5 && \
    ln -s /lib/x86_64-linux-gnu/libtinfo.so.6 /usr/lib/libtinfo.so.5 && \
    rm -rf /var/lib/apt/lists/*

# 安装 code-server 和 vscode 常用插件
RUN curl -fsSL https://code-server.dev/install.sh | sh \
  && code-server --install-extension redhat.vscode-yaml \
  && code-server --install-extension eamodio.gitlens \
  && code-server --install-extension tencent-cloud.coding-copilot \
  && code-server --install-extension vscjava.vscode-java-pack \
  && code-server --install-extension cnbcool.cnb-welcome \
  && echo done


COPY scripts ./scripts

RUN sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" && \
    git clone https://github.com/zsh-users/zsh-autosuggestions ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions && \
    git clone https://github.com/zsh-users/zsh-syntax-highlighting.git ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting && \
    chmod +x ./scripts/*.sh && \
    ./scripts/add-zsh-plugins.sh zsh-autosuggestions zsh-syntax-highlighting && \
    ./scripts/set-zsh-env.sh && \
    echo 'setopt NO_AUTO_REMOVE_SLASH' >> /root/.zshrc && \
    mkdir -p ~/.oh-my-zsh/completions && \
    chsh -s $(which zsh)

RUN sed -i '1isetopt NULL_GLOB 2>/dev/null\n\
source /etc/profile\n\
unsetopt NULL_GLOB 2>/dev/null\n\
if command -v docker > /dev/null; then\n\
    docker completion zsh > ~/.oh-my-zsh/completions/_docker\n\
fi' $HOME/.zshrc


RUN curl https://cnb.cool/aosp/source/git-repo/-/git/raw/main/repo -o repo && \
    chmod +x repo && mv repo /usr/local/bin/

# 指定字符集支持命令行输入中文
ENV LANG=C.UTF-8 \
    LANGUAGE=C.UTF-8 \
    REPO_URL=https://cnb.cool/aosp/source/git-repo

# docker build -t docker.cnb.cool/${CNB_REPO_SLUG_LOWERCASE} . --push
