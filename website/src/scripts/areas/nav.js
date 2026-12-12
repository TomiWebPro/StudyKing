export function siteNav() {
  return {
    open: false,
    scrolled: false,
    init() {
      this.updateScroll = () => {
        this.scrolled = window.scrollY > 24;
      };
      this.updateScroll();
      window.addEventListener("scroll", this.updateScroll, { passive: true });

      this.media = window.matchMedia("(max-width: 950px)");
      this.onMediaChange = () => {
        if (!this.media.matches) this.open = false;
      };
      this.media.addEventListener("change", this.onMediaChange);
    },
    destroy() {
      window.removeEventListener("scroll", this.updateScroll);
      this.media?.removeEventListener("change", this.onMediaChange);
    },
    toggle() {
      this.open = !this.open;
    },
    close(refocus = false) {
      if (refocus && this.open) this.$refs.menuButton?.focus();
      this.open = false;
    },
  };
}
