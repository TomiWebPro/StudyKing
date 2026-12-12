const notes = {
  OpenRouter: "Use one API key to choose among hosted models.",
  OpenAI: "Your own OpenAI key, billed by OpenAI.",
  Ollama: "Run a model on your computer — no hosted key.",
  "Local endpoint": "Point StudyKing at your own model server.",
};

export function providerDemo() {
  return {
    value: "OpenRouter",
    notes,
    get note() {
      return this.notes[this.value];
    },
  };
}
