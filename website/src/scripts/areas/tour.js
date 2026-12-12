export function tourDialog() {
  return {
    open() {
      this.$refs.dialog.showModal();
    },
    close() {
      this.$refs.dialog.close();
    },
    backdrop(event) {
      if (event.target === this.$refs.dialog) this.close();
    },
  };
}
