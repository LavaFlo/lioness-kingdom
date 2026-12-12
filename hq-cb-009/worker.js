export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === "/__hq_cb_009_health") {
      return new Response("HQ-CB-009 synthetic smoke passed\n", {
        status: 200,
        headers: {
          "content-type": "text/plain; charset=utf-8",
          "cache-control": "no-store"
        }
      });
    }
    return new Response("HQ-CB-009 AIT synthetic module\n", {
      status: 200,
      headers: {
        "content-type": "text/plain; charset=utf-8",
        "cache-control": "no-store"
      }
    });
  }
};
