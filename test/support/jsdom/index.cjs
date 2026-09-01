// ponytail: adapter Picotests do not touch the DOM; use real jsdom if they grow UI assertions.
class Event {}

class Element {
  constructor() {
    this.innerHTML = "";
    this.textContent = "";
  }

  appendChild(child) {
    return child;
  }

  dispatchEvent() {
    return true;
  }
}

class Document {
  constructor() {
    this.body = new Element();
    this.app = new Element();
  }

  getElementById(id) {
    return id === "app" ? this.app : null;
  }

  querySelector() {
    return null;
  }

  querySelectorAll() {
    return [];
  }
}

class JSDOM {
  constructor(_html, options = {}) {
    const location = new URL(options.url || "http://localhost/");
    const document = new Document();
    this.window = {
      document,
      location,
      history: {},
      navigator: {},
      localStorage: {},
      Event,
      CustomEvent: Event,
      MouseEvent: Event,
      KeyboardEvent: Event,
      InputEvent: Event,
      FormData: globalThis.FormData,
      Element,
      Document,
      HTMLElement: Element,
      Node: Element,
      Text: Element,
      Response: globalThis.Response,
      fetch: globalThis.fetch,
    };
  }
}

module.exports = { JSDOM };
