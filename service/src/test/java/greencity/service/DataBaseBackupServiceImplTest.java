package greencity.service;

import com.google.cloud.storage.BlobInfo;
import com.google.cloud.storage.Storage;
import greencity.entity.DataBaseBackUpFiles;
import greencity.exception.exceptions.BadRequestException;
import greencity.exception.exceptions.NotFoundException;
import greencity.properties.BackupStorageProperties;
import greencity.repository.DataBaseBackUpFilesRepo;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.zip.GZIPInputStream;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.beans.factory.ObjectProvider;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class DataBaseBackupServiceImplTest {
    @Mock
    private DataBaseBackUpFilesRepo dataBaseBackUpFilesRepo;
    @Mock
    private BackupStorageProperties backupStorageProperties;
    @Mock
    private ObjectProvider<Storage> storageProvider;
    @Mock
    private Storage storage;

    @InjectMocks
    private DatabaseBackupServiceImpl databaseBackupService;

    @BeforeEach
    void setUp() {
        when(backupStorageProperties.isEnabled()).thenReturn(true);
        when(backupStorageProperties.getBucket()).thenReturn("gc-dev-db-backups");
        when(backupStorageProperties.getPrefix()).thenReturn("db-backups/");
        when(backupStorageProperties.getSignedUrlMinutes()).thenReturn(15L);
        when(storageProvider.getIfAvailable()).thenReturn(storage);
    }

    @Test
    void getBackUpDBUrlsReturnsSignedUrlsForObjectNames() throws Exception {
        LocalDateTime start = LocalDateTime.now().minusHours(1);
        LocalDateTime end = LocalDateTime.now();
        when(dataBaseBackUpFilesRepo.findAllByCreatedAtBetween(start, end))
            .thenReturn(Arrays.asList(
                new DataBaseBackUpFiles(1L, "db-backups/backup-1.sql.gz", LocalDateTime.now()),
                new DataBaseBackUpFiles(2L, "db-backups/backup-2.sql.gz", LocalDateTime.now())));
        when(storage.signUrl(any(BlobInfo.class), eq(15L), eq(TimeUnit.MINUTES), any(Storage.SignUrlOption.class)))
            .thenReturn(new URL("https://storage.googleapis.com/signed-1"),
                new URL("https://storage.googleapis.com/signed-2"));

        List<String> urls = databaseBackupService.getBackUpDBUrls(start, end);

        assertNotNull(urls);
        assertEquals(List.of("https://storage.googleapis.com/signed-1", "https://storage.googleapis.com/signed-2"),
            urls);
        ArgumentCaptor<BlobInfo> blob = ArgumentCaptor.forClass(BlobInfo.class);
        verify(storage, org.mockito.Mockito.times(2))
            .signUrl(blob.capture(), anyLong(), eq(TimeUnit.MINUTES), any(Storage.SignUrlOption.class));
        assertEquals("gc-dev-db-backups", blob.getAllValues().get(0).getBucket());
        assertEquals("db-backups/backup-1.sql.gz", blob.getAllValues().get(0).getName());
    }

    @Test
    void getBackUpDBUrlsKeepsLegacyUrls() {
        LocalDateTime start = LocalDateTime.now().minusHours(1);
        LocalDateTime end = LocalDateTime.now();
        when(dataBaseBackUpFilesRepo.findAllByCreatedAtBetween(start, end))
            .thenReturn(List.of(new DataBaseBackUpFiles(1L, "https://old.blob.example/backup.sql", end)));

        List<String> urls = databaseBackupService.getBackUpDBUrls(start, end);

        assertEquals(List.of("https://old.blob.example/backup.sql"), urls);
        verify(storage, never()).signUrl(any(BlobInfo.class), anyLong(), any(TimeUnit.class),
            any(Storage.SignUrlOption.class));
    }

    @Test
    void getBackUpDBUrlsEmptyList() {
        LocalDateTime start = LocalDateTime.now().minusHours(1);
        LocalDateTime end = LocalDateTime.now();
        when(dataBaseBackUpFilesRepo.findAllByCreatedAtBetween(start, end)).thenReturn(List.of());

        assertThrows(NotFoundException.class, () -> databaseBackupService.getBackUpDBUrls(start, end));
    }

    @Test
    void getBackUpDBUrlsInvalidTimeRange() {
        LocalDateTime start = LocalDateTime.now();
        LocalDateTime end = LocalDateTime.now().minusHours(1);

        assertThrows(BadRequestException.class, () -> databaseBackupService.getBackUpDBUrls(start, end));
    }

    @Test
    void getBackUpDBUrlsWhenBackupsDisabled() {
        LocalDateTime start = LocalDateTime.now().minusHours(1);
        LocalDateTime end = LocalDateTime.now();
        when(dataBaseBackUpFilesRepo.findAllByCreatedAtBetween(start, end))
            .thenReturn(List.of(new DataBaseBackUpFiles(1L, "db-backups/backup-1.sql.gz", end)));
        when(backupStorageProperties.isEnabled()).thenReturn(false);

        assertThrows(BadRequestException.class, () -> databaseBackupService.getBackUpDBUrls(start, end));
    }

    @Test
    void backupDatabaseWhenBackupsDisabled() {
        when(backupStorageProperties.isEnabled()).thenReturn(false);

        assertThrows(BadRequestException.class, () -> databaseBackupService.backupDatabase());
        verify(storage, never()).create(any(BlobInfo.class), any(byte[].class), any(Storage.BlobTargetOption.class));
    }

    @Test
    void uploadBackupStoresGzippedDumpAndObjectName() throws IOException {
        byte[] dump = "CREATE TABLE t (id int);\n".getBytes(StandardCharsets.UTF_8);
        when(dataBaseBackUpFilesRepo.save(any(DataBaseBackUpFiles.class)))
            .thenAnswer(invocation -> invocation.getArgument(0));

        String objectName = databaseBackupService.uploadBackup(storage, dump);

        assertTrue(objectName.matches("db-backups/backup-\\d{8}T\\d{6}Z\\.sql\\.gz"), objectName);
        ArgumentCaptor<BlobInfo> blob = ArgumentCaptor.forClass(BlobInfo.class);
        ArgumentCaptor<byte[]> content = ArgumentCaptor.forClass(byte[].class);
        verify(storage).create(blob.capture(), content.capture(), any(Storage.BlobTargetOption.class));
        assertEquals("gc-dev-db-backups", blob.getValue().getBucket());
        assertEquals(objectName, blob.getValue().getName());
        assertEquals("application/gzip", blob.getValue().getContentType());
        try (GZIPInputStream in = new GZIPInputStream(new ByteArrayInputStream(content.getValue()))) {
            assertArrayEquals(dump, in.readAllBytes());
        }
        ArgumentCaptor<DataBaseBackUpFiles> saved = ArgumentCaptor.forClass(DataBaseBackUpFiles.class);
        verify(dataBaseBackUpFilesRepo).save(saved.capture());
        assertEquals(objectName, saved.getValue().getUrl());
    }
}
