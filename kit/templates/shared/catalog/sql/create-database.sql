-- Execute par attach_box.ps1 avec le compte sa ; peut etre relance sans risque.
-- __DB__ et __PASSWORD__ sont remplaces en memoire : le mot de passe n'est jamais ecrit dans ce fichier.
SET NOCOUNT ON;
IF DB_ID(N'__DB__') IS NULL
BEGIN
    CREATE DATABASE [__DB__];
    ALTER DATABASE [__DB__] SET READ_COMMITTED_SNAPSHOT ON;
END
GO
IF SUSER_ID(N'__DB___app') IS NULL
    CREATE LOGIN [__DB___app] WITH PASSWORD = N'__PASSWORD__', DEFAULT_DATABASE = [__DB__], CHECK_POLICY = ON;
GO
-- Permet aux tests de creer leurs propres bases. Ne pas donner dbcreator : il permet de supprimer les bases des autres.
GRANT CREATE ANY DATABASE TO [__DB___app];
GO
USE [__DB__];
GO
IF USER_ID(N'__DB___app') IS NULL
    CREATE USER [__DB___app] FOR LOGIN [__DB___app];
GO
-- Proprietaire de sa base seulement (migrations Entity Framework).
ALTER ROLE db_owner ADD MEMBER [__DB___app];
GO
