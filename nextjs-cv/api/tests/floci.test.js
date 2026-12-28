const request = require("supertest");
const { SQSClient, ReceiveMessageCommand, CreateQueueCommand, DeleteMessageCommand } = require("@aws-sdk/client-sqs");
const app = require("../src/server");

it.skipIf(!process.env.FLOCI_ENDPOINT)("Q114: POST /api/contact -> SQS, identifiant seul", async () => {
  const endpoint = process.env.FLOCI_ENDPOINT;
  expect(endpoint).toBe("http://127.0.0.1:4566");
  const client = new SQSClient({ endpoint, region: "us-east-1", useQueueUrlAsEndpoint: false,
    credentials: { accessKeyId: "test", secretAccessKey: "test" } });
  try {
    const { QueueUrl } = await client.send(new CreateQueueCommand({ QueueName: "contact" }));
    const res = await request(app).post("/api/contact").send({
      name: "Test Floci", email: "demo@example.org", message: "Notification locale",
    });
    expect(res.status).toBe(201);
    const expected = { event: "contact.saved", id: res.body.contact.id };
    for (let n = 0; n < 4; n++) {
      const { Messages = [] } = await client.send(new ReceiveMessageCommand({
        QueueUrl, MaxNumberOfMessages: 10, WaitTimeSeconds: 1,
      }));
      for (const message of Messages) {
        const body = JSON.parse(message.Body);
        if (body.id !== expected.id) continue;
        expect(body).toEqual(expected);
        console.log("POST /api/contact", res.status, "SQS", message.Body);
        await client.send(new DeleteMessageCommand({ QueueUrl, ReceiptHandle: message.ReceiptHandle }));
        return;
      }
    }
    throw Error("Missing SQS notification");
  } finally { client.destroy(); }
}, 15000);
