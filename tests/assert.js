import System from 'system';

const failures = [];
let passedCount = 0;

export function assertEqual(actual, expected, label) {
    const actualJson = JSON.stringify(actual);
    const expectedJson = JSON.stringify(expected);
    if (actualJson === expectedJson) {
        passedCount++;
        return;
    }
    failures.push(`${label}\n    esperado: ${expectedJson}\n    recebido: ${actualJson}`);
}

export function assertTrue(condition, label) {
    assertEqual(Boolean(condition), true, label);
}

export function finish() {
    for (const failure of failures)
        print(`FALHOU ${failure}`);
    print(`${passedCount} ok, ${failures.length} falha(s)`);
    System.exit(failures.length === 0 ? 0 : 1);
}
