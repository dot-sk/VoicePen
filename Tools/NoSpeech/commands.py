"""Public Mini Speech Commands, no changes to the archive."""
import io
import wave
import zipfile
from study import np, work, silero, run, environment


def words():
    with zipfile.ZipFile(work/'mini.zip') as archive:
        for name in sorted(archive.namelist()):
            if not name.startswith('mini_speech_commands/') or not name.endswith('.wav'):
                continue
            with wave.open(io.BytesIO(archive.read(name))) as src:
                assert (src.getframerate(),src.getnchannels(),src.getsampwidth())==(16000,1,2)
                x = np.frombuffer(src.readframes(src.getnframes()),'<i2').astype('f') / 32768
                yield name.split('/')[1],x


def loudest():
    for category,x in environment():
        blocks = x.reshape(5,16000)
        yield category,blocks[np.argmax(np.mean(blocks**2,axis=1))]


if __name__=='__main__':
    silero()
    run('loudest',loudest())
    run('commands',words())
