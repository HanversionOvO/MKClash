export const listen: (path: string) => boolean;
export const connect: (path: string) => boolean;
export const serve: (descriptor: number, path: string, token: string) => boolean;
export const receive: () => number;
export const connected: () => boolean;
export const networkChanged: () => boolean;
export const traffic: (onlyProxy: boolean) => number[];
export const close: () => void;
