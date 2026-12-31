/* SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org> */

/* neuron-microbench.c — micro-benchmark of the neuron core: forward
 * latency, dense vs sparse (10^12) models, save/load size.
 *
 * Build (from the neuron-translator repo root):
 *   gcc -std=c23 -D_GNU_SOURCE -O2 -I include -o /tmp/neuron-microbench \
 *       ../GNU-AI-SOFTWARE/benchmarks/neuron-microbench.c \
 *       src/neuron.c src/commands.c -lm
 * Run: /tmp/neuron-microbench
 */
#include <fcntl.h>
#include <sys/stat.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "neuron.h"
#include "commands.h"

static double now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}

int main(void)
{
    /* dense 10,20,5 */
    uint16_t layers[MAX_LAYERS] = { 10, 20, 5 };
    CompactNeuralNetwork a = {0};
    if (network_init(&a, 3, layers) != 0) return 2;
    float in[10];
    for (int i = 0; i < 10; i++) in[i] = 0.5f;
    memcpy(a.input_buffer, in, sizeof in);
    network_forward(&a);   /* warm-up */
    double t0 = now_ms();
    int N = 1000;
    for (int i = 0; i < N; i++) {
        memcpy(a.input_buffer, in, sizeof in);
        network_forward(&a);
    }
    double dense_us = (now_ms() - t0) * 1e3 / N;
    printf("dense 10,20,5 forward: %.1f us/pass\n", dense_us);
    network_free(&a);

    /* sparse 1000,1000000,1000000 (~10^12 logical weights) */
    uint32_t big[MAX_LAYERS] = { 1000u, 1000000u, 1000000u };
    CompactNeuralNetwork s = {0};
    if (network_init_sparse(&s, 3, big, 0) != 0) return 2;
    printf("sparse logical parameters: %zu\n", s.total_weights + s.total_biases);
    float *bin = calloc(1000, sizeof(float));
    for (int i = 0; i < 1000; i++) bin[i] = 0.5f;
    memcpy(s.input_buffer, bin, 1000 * sizeof(float));
    free(bin);
    network_forward(&s);
    t0 = now_ms();
    N = 20;
    for (int i = 0; i < N; i++) network_forward(&s);
    printf("sparse 10^12 forward: %.2f ms/pass\n", (now_ms() - t0) / N);

    /* mkstemp reserves an UNPREDICTABLE name and creates the file 0600;
     * keep it in place (do NOT remove + let network_save recreate it —
     * that reopens the unlink/symlink race) and re-check with O_NOFOLLOW
     * that we are still writing a regular file we own. */
    char path[] = "/tmp/neuron-microbench-XXXXXX";
    int fd = mkstemp(path);
    if (fd < 0) { perror("mkstemp"); return 2; }
    fchmod(fd, 0600);
    close(fd);
    int check = open(path, O_RDONLY | O_NOFOLLOW);
    if (check < 0) { perror("open O_NOFOLLOW"); remove(path); return 2; }
    close(check);
    if (network_save(&s, path)) {
        FILE *f = fopen(path, "rb");
        fseek(f, 0, SEEK_END);
        printf("sparse .nn v3 size: %ld bytes\n", ftell(f));
        fclose(f);
    }
    remove(path);
    network_free(&s);
    return 0;
}
