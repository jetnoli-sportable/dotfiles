# Sandboxed runner for wb.sh's *.test.sh suite. Several of these tests
# `source` wb.sh directly (to call its internal functions), and wb.sh's own
# top-level scope has already caused one real incident (2026-07-10: a
# variable-name collision on CODE_DIR turned a test's own `rm -rf
# "$scratch_dir"` into `rm -rf ~/code`). Running the suite in a container
# with no real ~/code to hit contains any repeat of that class of bug to a
# throwaway filesystem, regardless of what future test code does.
#
# Build:  docker build -t wb-tests -f scripts/.config/scripts/tmux/tests/Dockerfile .
# Run one test:
#   docker run --rm -v "$(pwd)":/repo:ro -w /repo wb-tests \
#     bash scripts/.config/scripts/tmux/tests/wb-new.test.sh
# Run the whole suite:
#   docker run --rm -v "$(pwd)":/repo:ro -w /repo wb-tests
# The suites that read tracks need a wb-store with the `track` command
# (tests/track-store.sh); add to either run:
#   -v "$HOME/.local/bin/wb-store":/wb-store:ro -e WB_STORE_BIN=/wb-store

FROM ubuntu:24.04

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
       bash zsh git tmux gawk mawk coreutils grep sed ca-certificates bsdextrautils jq locales stow \
    && rm -rf /var/lib/apt/lists/*

# en_US.UTF-8 for wb-frontmatter.test.sh's wb_tsv_split locale loop.
RUN locale-gen en_US.UTF-8

ADD --checksum=sha256:a74740047e73b2b380d63a474282814063d10650cd6cc95efa16d1713c7e616c \
    https://github.com/neovim/neovim/releases/download/v0.11.4/nvim-linux-x86_64.tar.gz /tmp/nvim.tgz
RUN tar -xzf /tmp/nvim.tgz -C /opt && ln -s /opt/nvim-linux-x86_64/bin/nvim /usr/local/bin/nvim && rm /tmp/nvim.tgz

RUN git config --system --add safe.directory '*'

COPY scripts/.config/scripts/tmux/tests/docker/in-tmux.sh /usr/local/bin/in-tmux.sh
COPY scripts/.config/scripts/tmux/tests/docker/wl-copy scripts/.config/scripts/tmux/tests/docker/wl-paste /usr/local/bin/

# HOME has no code/ dir at all in the image — even a fresh CODE_DIR-shaped
# bug can't reach real data, since there is none to reach.
ENV HOME=/home/tester
RUN useradd -ms /bin/bash tester
USER tester
COPY --chown=tester scripts/.config/scripts/tmux/tests/docker/tmux.conf /home/tester/.config/tmux/tmux.conf
WORKDIR /repo

# Mount the repo read-only (-v ...:/repo:ro) so nothing the tests do, even a
# runaway rm -rf, can touch the host checkout either. Tests write their own
# fixtures under /tmp inside the container, which is always writable.
ENTRYPOINT ["/usr/local/bin/in-tmux.sh"]
CMD ["bash", "-c", "set -e; fail=0; for t in scripts/.config/scripts/tmux/tests/*.test.sh; do echo \"=== $t ===\"; bash \"$t\" || fail=1; done; exit $fail"]
