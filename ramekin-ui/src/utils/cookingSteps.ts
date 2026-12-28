export function cookingSteps(instructions: string) {
  return instructions
    .split("\n")
    .map((line) => line.trim())
    .filter(Boolean);
}
