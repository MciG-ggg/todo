// Who is making the current change: mutate puts the request's actor here before it runs an operation, and operations that
// sign what they write (comments) read it. mutate runs synchronously, so one value per process is enough.
let current = "board";

export const setActor = (actor) => { current = actor; };
export const currentActor = () => current;
