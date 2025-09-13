import express, { Request, Response } from "express";

const app = express();
app.use(express.json());

app.get("/hello", (req: Request, res: Response) => {
  res.json({ message: "Hello from Node.js on port 3000!" });
});

app.post("/echo", (req: Request, res: Response) => {
  res.json({ you_sent: req.body });
});

app.get("/users/:id", (req: Request, res: Response) => {
  res.json({ id: req.params.id });
});

const port = 3000;
app.listen(port, () => {
  console.log(`App listening on http://localhost:${port}`);
});
