// Shared Alpine factory for a single-selection group (tabs, chips, segmented
// controls). The HTML owns the markup; this owns the state and ARIA contract.
export function choice(initial) {
  return {
    value: initial,
    pick(next) {
      this.value = next;
    },
    selected(value) {
      return this.value === value;
    },
  };
}
