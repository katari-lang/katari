import { indexResponse } from "../docs/reading";
export function GET(request: Request) {
  return indexResponse(request, "index");
}
