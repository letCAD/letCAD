// Reading and writing files.
#include "Bridge.hpp"

#include <BRep_Builder.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRepTools.hxx>
#include <IFSelect_ReturnStatus.hxx>
#include <IGESControl_Reader.hxx>
#include <Interface_Static.hxx>
#include <Poly_Triangulation.hxx>
#include <RWStl.hxx>
#include <STEPControl_Reader.hxx>
#include <STEPControl_Writer.hxx>
#include <StlAPI_Writer.hxx>
#include <TopTools_FormatVersion.hxx>

#include <fstream>

std::mutex &filesLock() {
    static std::mutex lock;
    return lock;
}

KBMade kbReadBREP(const char *path) {
    return made([&] {
        std::ifstream file(path, std::ios::binary);
        if (!file) return TopoDS_Shape();
        // Open Cascade crashes on a file that stops halfway, so reading past its end throws instead
        file.exceptions(std::ios::eofbit | std::ios::failbit | std::ios::badbit);
        TopoDS_Shape shape;
        BRepTools::Read(shape, file, BRep_Builder());
        return shape;
    });
}

template <typename Reader> static TopoDS_Shape read(const char *path) {
    const std::lock_guard<std::mutex> alone(filesLock());
    Reader reader;
    if (reader.ReadFile(path) != IFSelect_RetDone || reader.TransferRoots() < 1) return TopoDS_Shape();
    return reader.OneShape();
}

KBMade kbReadSTEP(const char *path) {
    return made([&] { return read<STEPControl_Reader>(path); });
}

KBMade kbReadIGES(const char *path) {
    return made([&] { return read<IGESControl_Reader>(path); });
}

KBMade kbReadSTL(const char *path) {
    return made([&] {
        const occ::handle<Poly_Triangulation> mesh = RWStl::ReadFile(path);
        if (mesh.IsNull() || mesh->NbTriangles() == 0) return TopoDS_Shape();
        // one face of all the triangles, with no surface under it
        TopoDS_Face face;
        BRep_Builder().MakeFace(face, mesh);
        return TopoDS_Shape(face);
    });
}

bool kbWriteBREP(KBIn shape, const char *path, bool triangles, bool normals) {
    return answer(false, [&] { return BRepTools::Write(shape->shape, path, triangles, normals, TopTools_FormatVersion_CURRENT); });
}

bool kbWriteSTEP(KBIn shape, const char *path, const char *name) {
    return answer(false, [&] {
        const std::lock_guard<std::mutex> alone(filesLock());
        STEPControl_Writer writer;
        if (name) Interface_Static::SetCVal("write.step.product.name", name);
        return writer.Transfer(shape->shape, STEPControl_AsIs) == IFSelect_RetDone && writer.Write(path) == IFSelect_RetDone;
    });
}

bool kbWriteSTL(KBIn shape, const char *path, double deflection, bool ascii) {
    return answer(false, [&] {
        if (!(deflection > 0)) return false;
        BRepMesh_IncrementalMesh(shape->shape, deflection);
        StlAPI_Writer writer;
        writer.ASCIIMode() = ascii;
        return writer.Write(shape->shape, path);
    });
}
