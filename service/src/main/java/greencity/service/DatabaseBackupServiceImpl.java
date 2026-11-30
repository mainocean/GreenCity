package greencity.service;

import com.google.cloud.storage.BlobId;
import com.google.cloud.storage.BlobInfo;
import com.google.cloud.storage.Storage;
import greencity.constant.ErrorMessage;
import greencity.entity.DataBaseBackUpFiles;
import greencity.exception.exceptions.BadRequestException;
import greencity.exception.exceptions.NotFoundException;
import greencity.properties.BackupStorageProperties;
import greencity.repository.DataBaseBackUpFilesRepo;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.time.Clock;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.zip.GZIPOutputStream;
import lombok.AllArgsConstructor;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

/**
 * Service implementation for handling database backup operations. Dumps are
 * gzipped and stored in Google Cloud Storage; the database keeps the object
 * name, and readers get short-lived V4 signed URLs instead of public links.
 */
@Service
@Slf4j
@RequiredArgsConstructor
public class DatabaseBackupServiceImpl implements DataBaseBackUpService {
    private static final DateTimeFormatter OBJECT_TIME_FORMAT =
        DateTimeFormatter.ofPattern("yyyyMMdd'T'HHmmss'Z'").withZone(ZoneOffset.UTC);

    private final DataBaseBackUpFilesRepo dataBaseBackUpFilesRepo;
    private final BackupStorageProperties backupStorageProperties;
    private final ObjectProvider<Storage> storageProvider;
    private final Clock clock = Clock.systemUTC();

    @Value("${spring.datasource.url}")
    private String datasourceUrl;

    @Value("${spring.datasource.username}")
    private String datasourceUser;

    @Value("${spring.datasource.password}")
    private String datasourcePassword;

    @Value("${pg.dump.path}")
    private String path;

    /**
     * Creates a backup of the database by executing the pg_dump command. Extracts
     * database connection details from the datasource URL and uses them to run the
     * backup.
     */
    @Override
    public void backupDatabase() {
        Storage storage = requireStorage();
        DatabaseDetails dbDetails = extractDatabaseDetails(datasourceUrl);

        ByteArrayOutputStream byteArrayOutputStream = new ByteArrayOutputStream();

        try {
            ProcessBuilder processBuilder =
                new ProcessBuilder(path,
                    "-h", dbDetails.host,
                    "-p", dbDetails.port,
                    "-U", datasourceUser, "-d",
                    dbDetails.dbName);

            processBuilder.environment().put("PGPASSWORD", datasourcePassword);

            Process process = processBuilder.start();

            int exitCode;
            try (ExecutorService executorService = Executors.newFixedThreadPool(2)) {
                executorService.submit(() -> readProcessOutput(process.getInputStream(), byteArrayOutputStream));
                executorService.submit(() -> logProcessErrors(process.getErrorStream()));

                exitCode = process.waitFor();
                executorService.shutdown();
                executorService.awaitTermination(2, TimeUnit.MINUTES);
            }

            if (exitCode == 0) {
                uploadBackup(storage, byteArrayOutputStream.toByteArray());
                log.info("Backup completed successfully");
            } else {
                log.error("Backup failed, pg_dump exit code {}", exitCode);
                throw new BadRequestException(ErrorMessage.BACKUP_FAILED);
            }
        } catch (IOException | InterruptedException e) {
            log.error("Error during backup process", e);
            Thread.currentThread().interrupt();
        }
    }

    /**
     * {@inheritDoc}
     */
    @Override
    public List<String> getBackUpDBUrls(LocalDateTime start, LocalDateTime end) {
        if (start == null || end == null || start.isAfter(end) || end.isBefore(start)) {
            throw new BadRequestException(ErrorMessage.INVALID_TIME_RANGE);
        }

        List<String> objectNames = dataBaseBackUpFilesRepo.findAllByCreatedAtBetween(start, end)
            .stream()
            .map(DataBaseBackUpFiles::getUrl)
            .collect(Collectors.toList());

        if (objectNames.isEmpty()) {
            throw new NotFoundException(ErrorMessage.NOT_FOUND_IN_CURRENT_TIME_RANGE);
        }
        Storage storage = requireStorage();
        return objectNames.stream()
            .map(objectName -> toDownloadUrl(storage, objectName))
            .collect(Collectors.toList());
    }

    private DatabaseDetails extractDatabaseDetails(String url) {
        String host = "localhost";
        String port = "5432";
        String dbName = "";

        Pattern pattern = Pattern.compile("jdbc:postgresql://([^:/]+)(?::(\\d+))?/([^?]+)");
        Matcher matcher = pattern.matcher(url);
        if (matcher.find()) {
            host = matcher.group(1);
            if (matcher.group(2) != null) {
                port = matcher.group(2);
            }
            dbName = matcher.group(3);
        }
        return new DatabaseDetails(host, port, dbName);
    }

    private void readProcessOutput(InputStream inputStream, OutputStream outputStream) {
        try (InputStream in = inputStream) {
            in.transferTo(outputStream);
        } catch (IOException e) {
            log.error("Error reading process output", e);
        }
    }

    private void logProcessErrors(InputStream errorStream) {
        try (BufferedReader errorReader = new BufferedReader(new InputStreamReader(errorStream))) {
            String line;
            while ((line = errorReader.readLine()) != null) {
                log.error(line);
            }
        } catch (IOException e) {
            log.error("Error reading process errors", e);
        }
    }

    /**
     * Gzips the dump, uploads it to the backup bucket and records the object name.
     *
     * @param storage GCS client
     * @param sqlDump plain SQL produced by pg_dump
     * @return object name in the bucket
     */
    String uploadBackup(Storage storage, byte[] sqlDump) {
        String objectName = backupStorageProperties.getPrefix() + "backup-"
            + OBJECT_TIME_FORMAT.format(clock.instant()) + ".sql.gz";
        BlobInfo blobInfo = BlobInfo.newBuilder(BlobId.of(backupStorageProperties.getBucket(), objectName))
            .setContentType("application/gzip")
            .build();
        storage.create(blobInfo, gzip(sqlDump), Storage.BlobTargetOption.doesNotExist());
        saveBackUpToDB(objectName);
        log.info("Backup uploaded to gs://{}/{}", blobInfo.getBucket(), objectName);
        return objectName;
    }

    private String toDownloadUrl(Storage storage, String objectName) {
        // Rows written before GC-06 hold full Azure URLs; return them unchanged.
        if (objectName.startsWith("http://") || objectName.startsWith("https://")) {
            return objectName;
        }
        BlobInfo blobInfo = BlobInfo.newBuilder(BlobId.of(backupStorageProperties.getBucket(), objectName)).build();
        return storage.signUrl(blobInfo, backupStorageProperties.getSignedUrlMinutes(), TimeUnit.MINUTES,
            Storage.SignUrlOption.withV4Signature()).toString();
    }

    private Storage requireStorage() {
        Storage storage = backupStorageProperties.isEnabled() ? storageProvider.getIfAvailable() : null;
        if (storage == null) {
            throw new BadRequestException(ErrorMessage.BACKUP_DISABLED);
        }
        return storage;
    }

    private static byte[] gzip(byte[] data) {
        ByteArrayOutputStream compressed = new ByteArrayOutputStream();
        try (GZIPOutputStream gzipOutputStream = new GZIPOutputStream(compressed)) {
            gzipOutputStream.write(data);
        } catch (IOException e) {
            throw new IllegalStateException("Cannot gzip backup", e);
        }
        return compressed.toByteArray();
    }

    private void saveBackUpToDB(String objectName) {
        DataBaseBackUpFiles backUp = DataBaseBackUpFiles.builder()
            .url(objectName)
            .createdAt(LocalDateTime.now())
            .build();
        DataBaseBackUpFiles saved = dataBaseBackUpFilesRepo.save(backUp);
        log.info("Successfully saved backup with id: {}", saved.getId());
    }

    @AllArgsConstructor
    private static class DatabaseDetails {
        String host;
        String port;
        String dbName;
    }
}
