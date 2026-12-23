// The fixture's backend. GET / answers once it is up; POST / with {token, words} sends that phone a real push through
// APNs' sandbox and answers what APNs said. It listens on OURO_BACKEND_PORT, which the runner picks. Its key comes from the environment (OURO_BACKEND_ENV): APNS_KEY (the .p8,
// line breaks as \n), APNS_KEY_ID, APNS_TEAM_ID and APNS_TOPIC.
import http from "node:http";
import http2 from "node:http2";
import { createPrivateKey, sign } from "node:crypto";

const { APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC } = process.env;
const part = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");

function jwt() {
  const input = `${part({ alg: "ES256", kid: APNS_KEY_ID })}.${part({ iss: APNS_TEAM_ID, iat: Math.floor(Date.now() / 1000) })}`;
  const key = createPrivateKey(APNS_KEY.replace(/\\n/g, "\n"));
  return `${input}.${sign("sha256", Buffer.from(input), { key, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
}

function push(token, words) {
  return new Promise((resolve, reject) => {
    const apns = http2.connect("https://api.sandbox.push.apple.com");
    apns.on("error", reject);
    const request = apns.request({
      ":method": "POST", ":path": `/3/device/${token}`, authorization: `bearer ${jwt()}`,
      "apns-topic": APNS_TOPIC, "apns-push-type": "alert", "apns-priority": "10",
    });
    let status = 0, body = "";
    request.on("error", reject);
    request.on("response", (headers) => (status = headers[":status"]));
    request.on("data", (data) => (body += data));
    request.on("end", () => { apns.close(); resolve({ status, body }); });
    request.end(JSON.stringify({ aps: { alert: { title: "Two phones", body: words }, sound: "default" } }));
  });
}

http.createServer(async (request, response) => {
  let status = 200, body = "up";
  if (request.method === "POST") {
    try {
      let text = "";
      for await (const chunk of request) text += chunk;
      const { token, words } = JSON.parse(text);
      ({ status, body } = await push(token, words));
      console.log("APNs answered", status, body);
    } catch (error) {
      [status, body] = [500, String(error)];
      console.log(body);
    }
  }
  response.writeHead(status).end(body);
}).listen(process.env.OURO_BACKEND_PORT, "127.0.0.1");
