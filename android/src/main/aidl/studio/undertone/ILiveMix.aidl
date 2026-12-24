package studio.undertone;
import android.os.ParcelFileDescriptor;

interface ILiveMix {
    ParcelFileDescriptor open(IBinder owner) = 1;
    oneway void destroy() = 16777114;
}
