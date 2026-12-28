import { expect, it } from "vitest";
import raw from "../../../shared-test-vectors/cooking-steps.json?raw";
import { cookingSteps } from "./cookingSteps";
it.each(JSON.parse(raw) as { instructions: string; steps: string[] }[])(
  "separates cooking steps for $instructions",
  ({ instructions, steps }) => {
    expect(cookingSteps(instructions)).toEqual(steps);
  },
);
