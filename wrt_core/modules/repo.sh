#!/usr/bin/env bash
# 上游源码拉取、清理和复位。

clone_repo() {
    if [[ ! -d $BUILD_DIR ]]; then
        echo "克隆仓库: $REPO_URL 分支: $REPO_BRANCH"
        if ! git_retry clone --depth 1 -b "$REPO_BRANCH" "$REPO_URL" "$BUILD_DIR"; then
            echo "错误：克隆仓库 $REPO_URL 失败" >&2
            exit 1
        fi
    fi
}


clean_up() {
    if [[ ! -d "$BUILD_DIR" ]]; then
        echo "Build directory $BUILD_DIR does not exist"
        return
    fi
    cd "$BUILD_DIR"
    if [[ -f ".config" ]]; then
        \rm -f ".config"
    fi
    if [[ -d "tmp" ]]; then
        \rm -rf "tmp"
    fi
    if [[ -d "logs" ]]; then
        \rm -rf logs/*
    fi
    # The machine-specific files overlay is untracked/ignored and must not
    # leak stale files from a previous build into the next image.
    if [[ -d "files" ]]; then
        \rm -rf "files"
    fi
    if [[ -d "feeds" ]]; then
        ./scripts/feeds clean
    fi
    mkdir -p "tmp"
    echo "1" >"tmp/.build"
}


reset_feeds_conf() {
    # All source fixes must start from a clean tree, pinned or branch HEAD.
    git_retry clean -f -d

    if [[ $COMMIT_HASH != "none" ]]; then
        # A shallow clone of the branch may not contain the pinned object.
        if ! git cat-file -e "${COMMIT_HASH}^{commit}" 2>/dev/null; then
            git_retry fetch --depth 1 origin "$COMMIT_HASH"
        fi
        git_retry checkout --detach "$COMMIT_HASH"
        return
    fi

    git_retry reset --hard "origin/$REPO_BRANCH"
    git_retry clean -f -d
    git_retry pull
}
