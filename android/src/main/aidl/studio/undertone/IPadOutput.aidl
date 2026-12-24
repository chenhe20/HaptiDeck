package studio.undertone;

// Fixed controller effects only. The service selects the connected targets.
interface IPadOutput {
    int update(IBinder owner, int pad, in byte[] effects, int louder) = 1;
    oneway void destroy() = 16777114;
}
